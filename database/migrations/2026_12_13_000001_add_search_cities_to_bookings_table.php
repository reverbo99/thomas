<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Remember the city pair the passenger actually searched for, so seat
     * availability can be computed on exactly that segment even when the
     * pickup/dropping values are stop names (e.g. "Mbezi Luis") rather than
     * route cities.
     */
    public function up(): void
    {
        Schema::table('bookings', function (Blueprint $table) {
            if (!Schema::hasColumn('bookings', 'search_from')) {
                $table->string('search_from', 255)->nullable();
            }
            if (!Schema::hasColumn('bookings', 'search_to')) {
                $table->string('search_to', 255)->nullable();
            }
        });
    }

    public function down(): void
    {
        Schema::table('bookings', function (Blueprint $table) {
            $columnsToDrop = [];
            if (Schema::hasColumn('bookings', 'search_from')) {
                $columnsToDrop[] = 'search_from';
            }
            if (Schema::hasColumn('bookings', 'search_to')) {
                $columnsToDrop[] = 'search_to';
            }
            if (!empty($columnsToDrop)) {
                $table->dropColumn($columnsToDrop);
            }
        });
    }
};
