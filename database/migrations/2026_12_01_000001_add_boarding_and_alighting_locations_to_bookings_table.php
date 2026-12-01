<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('bookings', function (Blueprint $table) {
            if (!Schema::hasColumn('bookings', 'boarding_location')) {
                $table->string('boarding_location', 255)->nullable();
            }
            if (!Schema::hasColumn('bookings', 'alighting_location')) {
                $table->string('alighting_location', 255)->nullable();
            }
        });
    }

    public function down(): void
    {
        Schema::table('bookings', function (Blueprint $table) {
            $columnsToDrop = [];
            if (Schema::hasColumn('bookings', 'boarding_location')) {
                $columnsToDrop[] = 'boarding_location';
            }
            if (Schema::hasColumn('bookings', 'alighting_location')) {
                $columnsToDrop[] = 'alighting_location';
            }
            if (!empty($columnsToDrop)) {
                $table->dropColumn($columnsToDrop);
            }
        });
    }
};
