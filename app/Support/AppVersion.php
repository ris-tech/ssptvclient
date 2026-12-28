<?php

namespace App\Support;

class AppVersion
{
    public static function file(): string
    {
        return storage_path('framework/app-version');
    }

    /**
     * Aktuelle deployte Version (kurzer Git-Commit-Hash), gecacht in einer Datei.
     */
    public static function current(): string
    {
        $file = self::file();
        if (is_file($file)) {
            $v = trim((string) @file_get_contents($file));
            if ($v !== '') {
                return $v;
            }
        }

        return self::refresh();
    }

    /**
     * Version neu aus Git ermitteln und cachen.
     */
    public static function refresh(): string
    {
        $v = trim((string) @shell_exec(
            "git -c safe.directory='*' -C ".escapeshellarg(base_path()).' rev-parse --short HEAD 2>/dev/null'
        ));
        if ($v === '') {
            $v = (string) time();
        }
        @file_put_contents(self::file(), $v);

        return $v;
    }
}
