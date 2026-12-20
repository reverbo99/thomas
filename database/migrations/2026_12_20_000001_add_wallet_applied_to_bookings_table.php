<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (!Schema::hasColumn('bookings', 'wallet_applied')) {
            Schema::table('bookings', function (Blueprint $table) {
                $table->decimal('wallet_applied', 15, 2)->default(0)->after('discount_amount');
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasColumn('bookings', 'wallet_applied')) {
            Schema::table('bookings', function (Blueprint $table) {
                $table->dropColumn('wallet_applied');
            });
        }
    }
};
