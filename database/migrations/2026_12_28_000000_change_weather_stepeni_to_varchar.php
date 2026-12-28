<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration
{
    /**
     * Run the migrations.
     */
    public function up(): void
    {
        // Die ursprüngliche Migration legte `stepeni` als decimal(2,1) an (nur -9.9..9.9).
        // Temperaturen können aber außerhalb liegen (z. B. -12.3 oder 14.5) → Overflow (SQLSTATE 22003).
        // Wie im Produktionsschema als String speichern, damit jeder Wert passt.
        DB::statement('ALTER TABLE weather MODIFY stepeni VARCHAR(10) NOT NULL');
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        DB::statement('ALTER TABLE weather MODIFY stepeni DECIMAL(2,1) NOT NULL');
    }
};
