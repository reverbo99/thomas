<?php

namespace Database\Seeders;

use App\Models\Booking;
use App\Models\BusOwnerAccount;
use App\Models\Campany;
use App\Models\bus;
use App\Models\route;
use App\Models\Schedule;
use App\Models\User;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\Hash;

/**
 * Creates one paid test ticket visible in customer, vendor, bus-company, and
 * admin/system booking history so printing can be tested end-to-end.
 *
 * Run with: php artisan db:seed --class=TestTicketBookingSeeder
 */
class TestTicketBookingSeeder extends Seeder
{
    private const PASSWORD = 'Test@12345';

    private const BOOKING_CODE = 'TEST-PRINT-0001';

    public function run(): void
    {
        $password = Hash::make(self::PASSWORD);

        // Customer: booking appears in /customer/mybooking
        $customer = User::updateOrCreate(
            ['email' => 'print.customer@hisgc.test'],
            [
                'name' => 'Print Test Customer',
                'password' => $password,
                'role' => 'customer',
                'phone' => '0715000010',
                'contact' => '0715000010',
                'status' => 'accept',
                'email_verified_at' => now(),
            ]
        );

        // Vendor: booking appears in /vender/history
        $vendor = User::updateOrCreate(
            ['email' => 'print.vendor@hisgc.test'],
            [
                'name' => 'Print Test Vendor',
                'password' => $password,
                'role' => 'vender',
                'phone' => '0715000011',
                'contact' => '0715000011',
                'status' => 'accept',
                'email_verified_at' => now(),
            ]
        );

        // Bus company owner: booking appears in /bus-company/history
        $companyUser = User::updateOrCreate(
            ['email' => 'print.company@hisgc.test'],
            [
                'name' => 'Print Test Bus Company',
                'password' => $password,
                'role' => 'bus_campany',
                'phone' => '0715000012',
                'contact' => '0715000012',
                'status' => 'accept',
                'email_verified_at' => now(),
            ]
        );

        $company = Campany::updateOrCreate(
            ['user_id' => $companyUser->id],
            [
                'name' => 'Print Test Express',
                'payment_number' => '0715000012',
                'status' => 1,
                'percentage' => 0,
                'commission_amount' => 0,
            ]
        );

        // Bus owner header details printed at the top of the ticket PDF.
        BusOwnerAccount::updateOrCreate(
            ['campany_id' => $company->id],
            [
                'registration_number' => 'TST 001 PRT',
                'tin' => '000000000',
                'office_number' => '0715000012',
                'box' => '12345',
                'street' => 'Test Street',
                'town' => 'Dar es Salaam',
                'city' => 'Dar es Salaam',
                'region' => 'Dar es Salaam',
                'country' => 'Tanzania',
            ]
        );

        $bus = bus::updateOrCreate(
            ['bus_number' => 'TST-PRINT-01'],
            [
                'campany_id' => $company->id,
                'bus_type' => 20,
                'total_seats' => 40,
                'conductor' => '0715000012',
                'conductor_name' => 'Print Test Conductor',
                'driver_name' => 'Print Test Driver',
                'driver_contact' => '0715000013',
                'accept_parcels' => 1,
                'seate_json' => json_encode([
                    'rows' => 1,
                    'cols' => 4,
                    'seats' => [
                        ['label' => 'A1', 'row' => 1, 'col' => 1],
                        ['label' => 'A2', 'row' => 1, 'col' => 2],
                        ['label' => 'A3', 'row' => 1, 'col' => 3],
                        ['label' => 'A4', 'row' => 1, 'col' => 4],
                    ],
                ]),
            ]
        );

        $route = route::updateOrCreate(
            [
                'bus_id' => $bus->id,
                'from' => 'Dar es Salaam',
                'to' => 'Arusha',
            ],
            [
                'route_start' => '08:00',
                'route_end' => '14:00',
                'price' => 40000,
                'distance' => 450,
            ]
        );

        $travelDate = now()->addDay()->toDateString();

        $schedule = Schedule::updateOrCreate(
            [
                'bus_id' => $bus->id,
                'route_id' => $route->id,
                'schedule_date' => $travelDate,
            ],
            [
                'from' => 'Dar es Salaam',
                'to' => 'Arusha',
                'start' => '08:00:00',
                'end' => '14:00:00',
            ]
        );

        $booking = Booking::updateOrCreate(
            ['booking_code' => self::BOOKING_CODE],
            [
                'campany_id' => $company->id,
                'bus_id' => $bus->id,
                'route_id' => $route->id,
                'schedule_id' => $schedule->id,
                'user_id' => $customer->id,
                'vender_id' => $vendor->id,
                'customer_name' => 'Print Test Customer',
                'customer_phone' => '0715000010',
                'customer_email' => 'print.customer@hisgc.test',
                'gender' => 'Male',
                'age' => 30,
                'infant_child' => 0,
                'age_group' => 'Adult',
                'seat' => 'A1',
                'passengers' => [
                    [
                        'seat' => 'A1',
                        'name' => 'Print Test Customer',
                        'phone' => '0715000010',
                        'age_group' => 'Adult',
                    ],
                ],
                'pickup_point' => 'Dar es Salaam',
                'dropping_point' => 'Arusha',
                'travel_date' => $travelDate,
                'busFee' => 40000,
                'amount' => 36000,
                'customer_paid_total' => 40900,
                'fee' => 1800,
                'service' => 810,
                'vender_fee' => 200,
                'vender_service' => 90,
                'vat' => 0,
                'fee_vat' => 0,
                'service_vat' => 0,
                'government_levy' => 2000,
                'system_service_fee' => 900,
                'discount' => '',
                'discount_amount' => 0,
                'distance' => 450,
                'bima' => 0,
                'bima_amount' => 0,
                'insuranceDate' => null,
                'has_excess_luggage' => 0,
                'excess_luggage_fee' => 0,
                'payment_method' => 'test_mode',
                'booking_channel' => 'in_person',
                'payment_status' => 'Paid',
                'trans_status' => 'success',
                'transaction_ref_id' => 'TEST-PRINT-REF-0001',
                'verification_code' => 'PRINTTEST',
                'tra_status' => null,
            ]
        );

        // Vendor history defaults to "Today" when no period is selected.
        // Keep the test booking timestamps current after every seed run.
        $booking->forceFill([
            'created_at' => now(),
            'updated_at' => now(),
        ])->save();

        if (isset($this->command)) {
            $this->command->info('Test booking ready: ' . self::BOOKING_CODE);
            $this->command->info('Login password for all test accounts: ' . self::PASSWORD);
            $this->command->info('Customer:    print.customer@hisgc.test  -> /customer/mybooking');
            $this->command->info('Vendor:      print.vendor@hisgc.test    -> /vender/history');
            $this->command->info('Bus company: print.company@hisgc.test   -> /bus-company/history');
            $this->command->info('Admin/System history: use your admin login -> /admin/history');
        }
    }
}
