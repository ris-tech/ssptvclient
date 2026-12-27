<?php

namespace App\Console\Commands;

use Illuminate\Console\Command;
use Illuminate\Support\Facades\File;

class SspUpdate extends Command
{
    /**
     * The name and signature of the console command.
     *
     * @var string
     */
    protected $signature = 'ssp:update';

    /**
     * The console command description.
     *
     * @var string
     */
    protected $description = 'Prüft GitHub (Branch main) auf Änderungen und wendet Updates an (git pull, composer, npm, migrate) – mit Maintenance-Screen, Stuck-Erkennung und Cache-Leerung.';

    /**
     * Git-Branch, der deployed wird.
     *
     * @var string
     */
    protected string $branch = 'main';

    /**
     * Nach dieser Zeit (Sekunden) gilt ein laufendes Update als hängengeblieben.
     *
     * @var int
     */
    protected int $stuckTimeout = 900;

    protected string $lockFile;
    protected string $maintenanceFile;
    protected string $basePath;

    public function __construct()
    {
        parent::__construct();
        $this->basePath = base_path();
        $this->lockFile = storage_path('framework/update.lock');
        $this->maintenanceFile = storage_path('framework/update-in-progress');
    }

    /**
     * Execute the console command.
     */
    public function handle(): int
    {
        File::ensureDirectoryExists(storage_path('framework'));

        // 1. Lock + Stuck-Erkennung
        if (File::exists($this->lockFile)) {
            $age = time() - (int) File::lastModified($this->lockFile);

            if ($age < $this->stuckTimeout) {
                $this->warn('Ein Update läuft bereits – überspringe.');
                return 0;
            }

            $this->warn('Hängengebliebenes Update erkannt (Lock älter als '.$this->stuckTimeout.' s) – räume auf und versuche erneut.');
            $this->endMaintenance();
        }

        File::put($this->lockFile, (string) time());

        try {
            return $this->runUpdate();
        } catch (\Throwable $e) {
            $this->error('Update fehlgeschlagen: '.$e->getMessage());
            $this->endMaintenance();
            $this->call('optimize:clear');
            return 1;
        } finally {
            File::delete($this->lockFile);
        }
    }

    /**
     * Der eigentliche Update-Ablauf.
     */
    protected function runUpdate(): int
    {
        $this->info('Prüfe auf Updates (Branch: '.$this->branch.') …');

        // 2. GitHub prüfen (fetch)
        $fetch = $this->shell('git fetch origin '.escapeshellarg($this->branch));
        if ($fetch['code'] !== 0) {
            $this->warn('git fetch fehlgeschlagen (offline?) – überspringe.');
            return 0;
        }

        $local = trim((string) @shell_exec('git -C '.escapeshellarg($this->basePath).' rev-parse HEAD'));
        $remote = trim((string) @shell_exec('git -C '.escapeshellarg($this->basePath).' rev-parse origin/'.$this->branch));

        if ($local === $remote) {
            $this->info('Keine neuen Änderungen auf GitHub.');
            return 0;
        }

        // Welche Dateien ändern sich (entscheidet über composer/npm)
        $diff = (string) @shell_exec('git -C '.escapeshellarg($this->basePath).' diff --name-only HEAD origin/'.$this->branch);

        // 3. Maintenance an (Frontend zeigt Wartungs-Overlay)
        $this->startMaintenance();

        // 4. Pull (sauberer Sync auf origin/main)
        $this->info('Änderungen gefunden – aktualisiere …');
        $pull = $this->shell('git fetch origin '.escapeshellarg($this->branch).' && git reset --hard origin/'.$this->branch);
        if ($pull['code'] !== 0) {
            throw new \RuntimeException('git pull fehlgeschlagen: '.$pull['output']);
        }

        // 5. Composer – nur wenn composer.json/composer.lock geändert wurde
        if (preg_match('/composer\.(json|lock)/', $diff)) {
            $this->info('Composer-Abhängigkeiten installieren …');
            $c = $this->shell(
                'export COMPOSER_ALLOW_SUPERUSER=1; '.
                'export COMPOSER_HOME='.escapeshellarg(storage_path('composer')).'; '.
                'composer install --no-dev --optimize-autoloader --no-interaction --ignore-platform-req=php'
            );
            if ($c['code'] !== 0) {
                throw new \RuntimeException('composer install fehlgeschlagen');
            }
        }

        // 6. npm – nur wenn package.json/package-lock.json geändert wurde
        if (preg_match('/package(-lock)?\.json/', $diff)) {
            $this->info('npm-Abhängigkeiten installieren …');
            $n = $this->shell('npm ci --no-audit --no-fund --cache '.escapeshellarg(storage_path('npm')).' 2>&1 || npm install --no-audit --no-fund 2>&1');
            if ($n['code'] !== 0) {
                throw new \RuntimeException('npm install fehlgeschlagen');
            }
        }

        // 7. Datenbank-Migrationen
        $this->info('Führe Migrationen aus …');
        $this->call('migrate', ['--force' => true]);

        // 8. Cache leeren
        $this->info('Leere Cache …');
        $this->call('optimize:clear');

        // 9. Maintenance beenden → Frontend lädt neu
        $this->endMaintenance();
        $this->info('Update erfolgreich abgeschlossen.');

        return 0;
    }

    /**
     * Maintenance-Flag setzen.
     */
    protected function startMaintenance(): void
    {
        File::ensureDirectoryExists(storage_path('framework'));
        File::put($this->maintenanceFile, (string) time());
        $this->line('<fg=yellow>Maintenance-Modus aktiv (Wartungs-Screen).</>');
    }

    /**
     * Maintenance-Flag entfernen.
     */
    protected function endMaintenance(): void
    {
        File::delete($this->maintenanceFile);
        $this->line('<fg=green>Maintenance-Modus beendet.</>');
    }

    /**
     * Shell-Befehl im Projektverzeichnis ausführen.
     *
     * @return array{code: int, output: string}
     */
    protected function shell(string $command): array
    {
        $output = [];
        $code = 0;
        exec('cd '.escapeshellarg($this->basePath).' && '.$command.' 2>&1', $output, $code);

        return ['code' => $code, 'output' => trim(implode("\n", $output))];
    }
}
