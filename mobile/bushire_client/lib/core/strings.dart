/// Shared UI copy (English defaults; Swahili for client flows lives in
/// [L10n] in `core/l10n.dart`).
abstract final class AppStrings {
  static const String brandName = 'HISGC Tickets';
  static const String brandTagline = 'Bus tickets & special hire';

  static const String loginTitle = 'Welcome back';
  static const String loginSubtitle = 'Use your customer account to continue';
  static const String emailLabel = 'Email';
  static const String passwordLabel = 'Password';
  static const String loginCta = 'Sign in';
  static const String registerHint = 'Need an account? Register';
  static const String registerComingSoon = 'Registration coming soon';
  static const String registerTitle = 'Create account';
  static const String registerSubtitle = 'Register to book special hire coasters';
  static const String registerCta = 'Register';
  static const String nameLabel = 'Full name';
  static const String phoneLabel = 'Phone';
  static const String confirmPasswordLabel = 'Confirm password';
  static const String haveAccount = 'Already have an account? Sign in';
  static const String alreadyHaveAccount = haveAccount;

  static const String emailRequired = 'Enter your email';
  static const String emailInvalid = 'Enter a valid email';
  static const String passwordRequired = 'Enter your password';
  static const String passwordTooShort = 'Password must be at least 6 characters';
  static const String nameRequired = 'Enter your name';
  static const String phoneRequired = 'Enter your phone number';
  static const String passwordMismatch = 'Passwords do not match';
  static const String fieldRequired = 'This field is required';

  /// Shown when DNS/host lookup or other low-level network failures occur.
  static const String networkUnavailable =
      "Can't reach the server. Check your internet connection and try again.";

  /// DNS / Failed host lookup — includes configured [ApiConfig.apiBaseUrl] at runtime.
  static String apiHostUnreachable(String apiBaseUrl) =>
      "Can't resolve API host ($apiBaseUrl). "
      'Use a reachable host or rebuild with '
      '--dart-define=API_BASE_URL=<url>';

  static const String requestTimedOut =
      'Request timed out. Check your connection and try again.';

  static const String welcome = 'Welcome';
  static const String homeTab = 'Home';
  static const String bookTab = 'Book';
  static const String tripsTab = 'My trips';
  static const String profileTab = 'Profile';
  /// Book tab app bar — customer starts a coaster hire from this list.
  static const String browseTitle = 'Book a coaster';
  static const String browseHint =
      'Choose a coaster to start your special hire booking';
  static const String anyDate = 'Any date';
  static const String anyTime = 'Any time';
  static const String filterBothRequired =
      'Set a date to check availability. Time is optional.';
  static const String myTrips = 'My trips';
  static const String tripsTitle = 'My trips';
  static const String profile = 'Profile';
  static const String logout = 'Log out';
  static const String save = 'Save';
  static const String retry = 'Retry';
  static const String cancel = 'Cancel';
  static const String confirm = 'Confirm';
  static const String comingSoon = 'Coming soon';
  static const String bookNow = 'Book now';
  static const String bookCta = 'Book now';
  static const String unavailable = 'Unavailable';
  static const String available = 'Available';
  static const String busy = 'Busy';

  static const String mapPlaceholder =
      'Map SDK not bundled — showing list / coordinates.';
  static const String mapPlaceholderHint =
      'Markers will appear here when Google Maps is added.';
  static const String filterDate = 'Date';
  static const String filterTime = 'Time';
  static const String applyFilters = 'Apply';
  static const String clearFilters = 'Clear';
  static const String noCoasters = 'No coasters available';
  static const String noCoastersHint =
      'No vehicles are available right now. Please refresh and try again.';
  /// Date/time only marks busy vs available — it does not remove coasters.
  static const String emptyCoastersHint =
      'No vehicles are available for this date and time. Try again later.';
  static const String locationPending = 'Location not shared yet';
  static const String emptyTrips = 'No trips yet. Book a coaster to get started.';
  static const String noTrips = 'No trips yet';
  static const String noTripsHint = 'Book a coaster from the Book tab.';
  static const String allStatuses = 'All';

  static const String plate = 'Plate';
  static const String features = 'Features';
  static const String model = 'Model';
  static const String color = 'Color';
  static const String capacity = 'Capacity';
  static const String seats = 'seats';
  static const String pricing = 'Pricing';
  static const String pricePerKm = 'Price per km';
  static const String minKm = 'Minimum km';
  static const String weekendSurcharge = 'Weekend surcharge';
  static const String nightSurcharge = 'Night surcharge';
  static const String driver = 'Driver';
  static const String noDriver = 'No driver assigned yet';
  static const String unavailableBookHint =
      'This coaster is busy for the selected time.';

  static const String bookingFormTitle = 'Book trip';
  static const String bookingForm = bookingFormTitle;
  static const String pricePreviewTitle = 'Price preview';
  static const String pricePreview = pricePreviewTitle;
  static const String continueToConfirm = 'Continue';
  static const String confirmTitle = 'Confirm booking';
  static const String confirmBooking = confirmTitle;
  static const String confirmSubtitle =
      'Pay with ClickPesa first. Your hire is saved only after payment succeeds, then enter passenger names.';
  static const String confirmCta = 'Confirm booking';
  static const String payWithClickPesa = 'Pay with ClickPesa';
  static const String confirmAndPay = 'Confirm & pay';
  static const String waitingForPayment =
      'Waiting for payment… Approve the prompt on your phone.';
  static const String paymentPollingHint =
      'We check payment status automatically. You can also tap Check payment.';
  static const String checkPayment = 'Check payment';
  static const String paymentStillPending =
      'Payment not confirmed yet. Keep waiting or try Check payment again.';
  static const String paymentPollTimedOut =
      'Still waiting for payment confirmation. Tap Check payment or re-send the prompt.';
  static const String enterPassengerNames = 'Enter passenger names';
  static const String enterPassengerNamesHint =
      'Add a name for each seat, then finish your booking.';
  static const String finishBooking = 'Finish booking';
  static const String paymentReceived = 'Payment received';
  static const String bookingConfirmed = 'Booking confirmed';
  static const String bookingCreated = 'Booking created';
  static const String bookingSuccess = bookingConfirmed;
  static const String viewTrips = 'View my trips';
  static const String summary = 'Summary';
  static const String coasterDetail = 'Coaster details';
  static const String pickupLocation = 'Pickup';
  static const String pickupLabel = pickupLocation;
  static const String dropoffLocation = 'Drop-off';
  static const String dropoffLabel = dropoffLocation;
  static const String hireDate = 'Hire date';
  static const String hireDateLabel = hireDate;
  static const String hireTimeLabel = 'Hire time';
  static const String startDateLabel = 'Start date';
  static const String startTimeLabel = 'Start time';
  static const String returnDate = 'Return';
  static const String returnDateLabel = 'Return date';
  static const String returnTimeLabel = 'Return time';
  static const String departureSchedule = 'Departure';
  static const String departureScheduleHint = 'When the hire starts';
  static const String returnSchedule = 'Return';
  static const String returnScheduleHint = 'Optional — multi-day hire end';
  static const String returnDateOptional = returnDateLabel;
  static const String returnTimeOptional = returnTimeLabel;
  static const String clearReturn = 'Clear';
  static const String mapPreviewHint =
      'Search pickup and drop-off to preview the route on the map';
  static const String calculatingRoute = 'Routing…';
  static const String routeDistancePending = 'Select both points';
  static const String routeSection = 'Route';
  static const String scheduleSection = 'Schedule';
  static const String detailsSection = 'Trip details';
  static const String bookingStepHint = 'Step 1 of 3 — route & schedule';
  static const String selectPlaceHint = 'Pick a suggestion from the list';
  static const String routeSectionTitle = 'Pickup & drop-off';
  static const String routeSectionHint =
      'Type an address to search OpenStreetMap, or tap the crosshair for your live location.';
  static const String passengersCount = 'Passengers';
  static const String passengersCountLabel = passengersCount;
  static const String passengers = passengersCount;
  static const String purpose = 'Purpose';
  static const String purposeLabel = 'Purpose (optional)';
  static const String notes = 'Notes';
  static const String notesLabel = 'Notes (optional)';
  static const String distanceKm = 'Distance';
  static const String distanceLabel = 'Distance (km)';
  static const String total = 'Total';
  static const String actualKm = 'Actual distance';
  static const String billableKm = 'Billable distance';
  static const String kmAmount = 'Distance amount';
  static const String surcharges = 'Surcharges';
  static const String noSurcharges = 'No surcharges';
  static const String orderStatus = 'Order';
  static const String paymentStatus = 'Payment';

  static const String tripDetailTitle = 'Trip details';
  static const String tripDetail = tripDetailTitle;
  static const String orderCode = 'Order';
  static const String nextStep = 'Next step';
  static const String trackTrip = 'Track trip';
  static const String cancelTrip = 'Cancel booking';
  static const String cancelTripConfirm = 'Cancel this booking?';
  static const String managePassengers = 'Passengers';
  static const String passengersTitle = 'Passengers';
  static const String passengersSubtitle =
      'Enter exactly the number of passenger names required.';
  static const String passengerName = 'Passenger name';
  static const String passengerPhoneOptional = 'Phone (optional)';
  static const String savePassengers = 'Save passengers';
  static const String passengersSaved = 'Passengers saved';

  static const String payDeposit = 'Pay deposit';
  static const String payDepositTitle = 'Pay deposit';
  static const String payBalance = 'Pay balance';
  static const String payBalanceTitle = 'Pay balance';
  static const String payCta = 'Send payment prompt';
  static const String syncPayment = 'Sync payment';
  static const String mpesaPhone = 'M-Pesa / USSD phone';
  static const String amountDue = 'Amount due';
  static const String paymentMethodHint =
      'A ClickPesa USSD prompt will be sent to this number.';
  static const String paymentSentHint =
      'Payment request sent. Approve on your phone — we sync in the background.';
  static const String resendPaymentPrompt = 'Re-send payment prompt';

  static const String lastSeen = 'Last seen';
  static const String locationMayBeOutdated = 'Location may be outdated';
  static const String locationUnavailable = 'Location not available yet';
  static const String trackPollingHint =
      'Updates every 20 seconds while in progress';
  static const String trackMapEmptyHint =
      'Driver location will appear on the map once shared';
  static const String pollingActive = 'Refreshing location…';
  static const String pollingStopped = 'Polling stopped';

  static const String editProfile = 'Edit profile';
  static const String calculatePrice = 'Calculate price';

  /// Passenger cap hint shown under the passengers field on the booking form.
  static String passengersCapacityHint(int capacity) =>
      'Max $capacity passenger${capacity == 1 ? '' : 's'} for this coaster';
  static String passengersOverCapacity(int capacity) =>
      'Cannot exceed coaster capacity of $capacity';
  static const String passengersSeatsLaterHint =
      'After successful ClickPesa payment your hire is saved, then you enter a name for each seat.';

  /// Friendly labels for `BookingModel.hireNextStep`.
  static const String nextStepPayDeposit = 'Pay deposit';
  static const String nextStepWaitOwner = 'Waiting for operator to accept';
  static const String nextStepPayBalance = 'Pay balance';
  static const String nextStepEnterPassengers = 'Enter passenger / seat names';
  static const String nextStepDone = 'All set';

  static String nextStepLabel(String? step) {
    switch (step) {
      case 'pay_deposit':
        return nextStepPayDeposit;
      case 'wait_owner':
        return nextStepWaitOwner;
      case 'pay_balance':
        return nextStepPayBalance;
      case 'enter_passengers':
        return nextStepEnterPassengers;
      case 'done':
        return nextStepDone;
      default:
        return step == null || step.isEmpty
            ? ''
            : step.replaceAll('_', ' ');
    }
  }

  static const String seatsSavedTitle = 'Seats';
  static const String seatUnnamed = 'Unnamed';
  static String seatNumberLabel(int n) => 'Seat $n';
  static const String passengersCountMissing =
      'Passenger count missing — reopen from trip details after refresh.';

  static const String reorder = 'Book again';
  static const String transferOrder = 'Transfer coaster';
  static const String refundRequest = 'Request refund';
  static const String downloadReceipt = 'Download receipt';
  static const String printReceipt = 'Print receipt';
  static const String selectCoaster = 'Select coaster';
  static const String refundReason = 'Reason (optional)';
  static const String refundPhone = 'Refund phone (optional)';
  static const String refundBank = 'Bank name (optional)';
  static const String refundBankAccount = 'Bank account (optional)';
  static const String submitRefund = 'Submit refund request';
  static const String confirmTransfer = 'Transfer';
  static const String noOtherCoasters = 'No other coasters available';
  static const String reorderPrefillApplied = 'Trip details loaded — review and continue';
  static const String transferSuccess = 'Booking transferred';
  static const String refundSuccess = 'Refund request submitted';
  static const String receiptOpened = 'Receipt opened';
  static const String receiptFailed = 'Could not open receipt';


  // ── Client ticketing app (guest + customer) ───────────────────────────────
  static const String appName = 'HISGC Tickets';
  static const String tripsTabClient = 'Trips';
  static const String specialHireTab = 'Special Hire';
  static const String accountTab = 'Account';
  static const String findMyTicket = 'Find my ticket';
  static const String loginRegister = 'Login / Register';
  static const String searchBuses = 'Search buses';
  static const String fromLabel = 'From';
  static const String toLabel = 'To';
  static const String dateLabel = 'Date';
  static const String passengersLabel = 'Passengers';
  static const String busClassLabel = 'Bus class';
  static const String anyClass = 'Any';
  static const String popularRoutes = 'Popular routes';
  static const String nextTrip = 'Next trip';
  static const String roundTrip = 'Round trip';
  static const String oneWay = 'One way';
  static const String selectTrip = 'Select trip';
  static const String noBusesFound = 'No buses found for this date';
  static const String tryNextDay = 'Try next day';
  static const String seatsLeft = 'seats left';
  static const String boardAtIntermediate = 'Boards at intermediate stop';
  static const String boardingPoint = 'Boarding point';
  static const String droppingPoint = 'Dropping point';
  static const String boardingLocation = 'Boarding location (optional)';
  static const String alightingLocation = 'Alighting location (optional)';
  static const String continueLabel = 'Continue';
  static const String selectSeats = 'Select seats';
  static const String seatsSelected = 'seat(s) selected';
  static const String passengersTitleClient = 'Passengers & extras';
  static const String passengerNameLabel = 'Full name';
  static const String passengerPhoneLabel = 'Phone number';
  static const String ageGroupLabel = 'Age group';
  static const String adult = 'Adult';
  static const String child = 'Child';
  static const String infant = 'Infant';
  static const String genderLabel = 'Gender';
  static const String ageLabel = 'Age';
  static const String couponCode = 'Coupon code';
  static const String applyCoupon = 'Apply';
  static const String insurance = 'Travel insurance';
  static const String insuranceHint =
      'Available for trips over 99 km and not departing today.';
  static const String excessLuggage = 'Excess luggage';
  static const String estimatedWeight = 'Estimated weight (kg)';
  static const String luggageDescription = 'Luggage description';
  static const String applyWallet = 'Apply wallet balance';
  static const String contactNumber = 'Contact number';
  static const String contactEmail = 'Contact email (optional)';
  static const String getTotal = 'Get total';
  static const String quoteReview = 'Review & pay';
  static const String fareLabel = 'Bus fare';
  static const String serviceFeeLabel = 'Service fee';
  static const String insuranceLabel = 'Insurance';
  static const String luggageFeeLabel = 'Excess luggage';
  static const String discountLabel = 'Discount';
  static const String walletAppliedLabel = 'Wallet applied';
  static const String payableTotal = 'Payable total';
  static const String paymentMethod = 'Payment method';
  static const String payNow = 'Pay now';
  static const String payWithWallet = 'Pay with wallet';
  static const String payCash = 'Cash (pay at office)';
  static const String resavePayLater = 'Reserve now, pay later';
  static const String resaveHint = 'Hold this seat for 24 hours and pay later.';
  static const String waitingForPaymentTitle = 'Waiting for payment';
  static const String checkPaymentNow = "I've paid — check now";
  static const String tryAnotherMethod = 'Try another method';
  static const String cancelBooking = 'Cancel booking';
  static const String paymentFailed = 'Payment failed';
  static const String ticketTitle = 'Ticket';
  static const String ticketReady = 'Your ticket is ready';
  static const String downloadPdf = 'Download PDF ticket';
  static const String printTicket = 'Print ticket';
  static const String cancelTicket = 'Cancel ticket';
  static const String requestRefund = 'Request refund';
  static const String rebookTicket = 'Rebook';
  static const String transferTicket = 'Transfer ticket';
  static const String payResaved = 'Pay resaved ticket';
  static const String cancelResaved = 'Cancel resaved ticket';
  static const String lookupTitle = 'Find my ticket';
  static const String lookupHint = 'Enter the phone number or email used at booking';
  static const String lookupButton = 'Find ticket';
  static const String noBookingsFound =
      'No bookings found. Check the phone number or email used when booking.';
  static const String otpTitle = 'Verify your email';
  static const String otpHint = 'Enter the 6-digit code we sent to your email';
  static const String verifyLabel = 'Verify';
  static const String resendCode = 'Resend code';
  static const String myTickets = 'My tickets';
  static const String upcoming = 'Upcoming';
  static const String past = 'Past';
  static const String allTrips = 'All';
  static const String noTripsYet = 'No trips yet';
  static const String bookTrip = 'Book a trip';
  static const String refundRequestTitle = 'Request refund';
  static const String payoutMethod = 'Payout method';
  static const String mobileMoney = 'Mobile money';
  static const String bank = 'Bank';
  static const String mobileNumber = 'Mobile number';
  static const String bankNumber = 'Bank account number';
  static const String rebookTitle = 'Rebook trip';
  static const String transferTitle = 'Transfer ticket';
  static const String selectDate = 'Select date';
  static const String loginTitleClient = 'Welcome back';
  static const String loginSubtitleClient = 'Sign in to your customer account';
  static const String registerTitleClient = 'Create account';
  static const String registerSubtitleClient = 'Save tickets and use your wallet';
  static const String logoutConfirm = 'Sign out of your account?';
  static const String profileTitle = 'Profile';
  static const String walletTitle = 'Wallet';
  static const String walletBalance = 'Wallet balance';
  static const String walletNote = 'Wallet is credited by cancellation refunds.';
  static const String changePassword = 'Change password';
  static const String currentPassword = 'Current password';
  static const String newPassword = 'New password';
  static const String languageLabel = 'Language';
  static const String english = 'English';
  static const String swahili = 'Kiswahili';
  static const String aboutLabel = 'About';
  static const String continueAsGuest = 'Continue as guest';
  static const String guestWelcome =
      'Login or create an account to save tickets and use wallet.';
  static const String loginToContinue = 'Login to continue';
  static const String roundTripTitle = 'Round trip';
  static const String outboundLeg = 'Outbound';
  static const String returnLeg = 'Return';
  static const String returnDateLabelClient = 'Return date';
  static const String checkoutTitle = 'Round trip checkout';
  static const String bothLegs = 'Both legs';
  static const String driverLabel = 'Driver';
  static const String seatLabel = 'Seat';
  static const String seatsLabel = 'Seats';
}

