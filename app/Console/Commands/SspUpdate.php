<?php

namespace App\Console\Commands;

use Illuminate\Console\Command;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use App\Support\AppVersion;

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

    /** Gemeldete Update-Schritte für die zentrale Übersicht. */
    protected array $steps = [];

    /** Zeitpunkt, ab dem der Maintenance-Modus aktiv ist (für Mindestdauer). */
    protected ?int $maintenanceStartedAt = null;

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
                $this->report('idle', 'Ажурирање већ траје – прескачем.');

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
            $this->pushStep('Грешка: '.$e->getMessage());
            $this->report('failed', 'Ажурирање није успело: '.$e->getMessage());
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
        $this->steps = [];
        $this->info('Prüfe auf Updates (Branch: '.$this->branch.') …');
        $this->pushStep('Провера GitHub-а (грана '.$this->branch.')');
        $this->report('checking', 'Провера нових измена …');

        // 2. GitHub prüfen (fetch)
        $fetch = $this->shell("git -c safe.directory='*' fetch origin ".escapeshellarg($this->branch));
        if ($fetch['code'] !== 0) {
            $this->warn('git fetch fehlgeschlagen – überspringe.');
            $this->line('  '.$fetch['output']);
            Log::warning('ssp:update git fetch fehlgeschlagen: '.$fetch['output']);
            $this->pushStep('git fetch није успео');
            $this->report('failed', '„git fetch“ није успео: '.mb_substr($fetch['output'], 0, 200));

            return 0;
        }

        $local = trim((string) @shell_exec("git -c safe.directory='*' -C ".escapeshellarg($this->basePath).' rev-parse HEAD 2>/dev/null'));
        $remote = trim((string) @shell_exec("git -c safe.directory='*' -C ".escapeshellarg($this->basePath).' rev-parse origin/'.$this->branch.' 2>/dev/null'));

        if ($local === $remote) {
            $this->info('Keine neuen Änderungen auf GitHub.');
            $this->pushStep('Нема нових измена');
            $this->report('success', 'Нема нових измена – систем је ажурниран.');

            return 0;
        }

        // Welche Dateien ändern sich (entscheidet über composer/npm)
        $diff = (string) @shell_exec("git -c safe.directory='*' -C ".escapeshellarg($this->basePath).' diff --name-only HEAD origin/'.$this->branch.' 2>/dev/null');

        // 3. Maintenance an (Frontend zeigt Wartungs-Overlay)
        $this->startMaintenance();
        $this->report('updating', 'Ажурирање је у току …');

        // 4. Pull (sauberer Sync auf origin/main)
        $this->info('Änderungen gefunden – aktualisiere …');
        $pull = $this->shell("git -c safe.directory='*' fetch origin ".escapeshellarg($this->branch)." && git -c safe.directory='*' reset --hard origin/".$this->branch);
        if ($pull['code'] !== 0) {
            throw new \RuntimeException('git pull fehlgeschlagen: '.$pull['output']);
        }
        $this->pushStep('Код ажуриран (git pull)');
        AppVersion::refresh();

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
            $this->pushStep('Composer зависимости инсталиране');
        }

        // 6. npm – nur wenn package.json/package-lock.json geändert wurde
        if (preg_match('/package(-lock)?\.json/', $diff)) {
            $this->info('npm-Abhängigkeiten installieren …');
            $n = $this->shell('npm ci --no-audit --no-fund --cache '.escapeshellarg(storage_path('npm')).' 2>&1 || npm install --no-audit --no-fund 2>&1');
            if ($n['code'] !== 0) {
                throw new \RuntimeException('npm install fehlgeschlagen');
            }
            $this->pushStep('npm зависимости инсталиране');
        }

        // 7. Datenbank-Migrationen
        $this->info('Führe Migrationen aus …');
        $this->call('migrate', ['--force' => true]);
        $this->pushStep('Миграције извршене');

        // 8. Cache leeren
        $this->info('Leere Cache …');
        $this->call('optimize:clear');
        $this->pushStep('Кеш очишћен');

        // 9. Maintenance beenden → Frontend lädt neu
        $this->endMaintenance();
        $this->info('Update erfolgreich abgeschlossen.');
        $this->report('success', 'Ажурирање успешно завршено.');

        return 0;
    }

    protected function pushStep(string $step): void
    {
        $this->steps[] = $step;
    }

    /**
     * Update-Status an den zentralen Server (muptv) melden.
     */
    protected function report(string $status, string $message): void
    {
        $url = rtrim((string) config('ssptvconfig.APP_SERVER_URL'), '/').'/api/update/report';
        $token = (string) config('ssptvconfig.REPORT_TOKEN');

        if ($token === '') {
            return;
        }

        try {
            $response = Http::timeout(10)
                ->withToken($token)
                ->post($url, [
                    'client' => (string) config('ssptvconfig.APP_SSP_URL'),
                    'client_name' => (string) config('ssptvconfig.APP_SSP_URL'),
                    'status' => $status,
                    'message' => $message,
                    'commit' => trim((string) @shell_exec("git -c safe.directory='*' -C ".escapeshellarg($this->basePath).' rev-parse HEAD 2>/dev/null')),
                    'version' => AppVersion::current(),
                    'branch' => $this->branch,
                    'steps' => $this->steps,
                ]);

            if ($response->failed()) {
                Log::warning('Update-Report abgelehnt (HTTP '.$response->status().'): '.mb_substr($response->body(), 0, 300));
                $this->warn('Update-Report an muptv fehlgeschlagen (HTTP '.$response->status().').');
            }
        } catch (\Throwable $e) {
            Log::error('Update-Report fehlgeschlagen: '.$e->getMessage());
        }
    }

    /**
     * Maintenance-Flag setzen.
     */
    protected function startMaintenance(): void
    {
        File::ensureDirectoryExists(storage_path('framework'));
        File::put($this->maintenanceFile, (string) time());
        $this->maintenanceStartedAt = time();
        $this->line('<fg=yellow>Maintenance-Modus aktiv (Wartungs-Screen).</>');
    }

    /**
     * Maintenance-Flag entfernen.
     */
    protected function endMaintenance(): void
    {
        // Mindestdauer sicherstellen, damit der Client den Wartungs-Screen beim
        // Polling garantiert erfasst (auch bei sehr schnellen Updates).
        $minSeconds = 10;
        if ($this->maintenanceStartedAt !== null) {
            $elapsed = time() - $this->maintenanceStartedAt;
            if ($elapsed < $minSeconds) {
                sleep($minSeconds - $elapsed);
            }
            $this->maintenanceStartedAt = null;
        }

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
        exec('cd '.escapeshellarg($this->basePath).' && export GIT_TERMINAL_PROMPT=0; '.$command.' 2>&1', $output, $code);

        return ['code' => $code, 'output' => trim(implode("\n", $output))];
    }
}
