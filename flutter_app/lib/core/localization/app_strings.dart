/// Hindi-first localization strings with Gujarati and English support.
class AppStrings {
  final String lang;
  const AppStrings(this.lang);

  String _pick(String hi, String gu, String en) {
    switch (lang) {
      case 'gu':
        return gu;
      case 'en':
        return en;
      default:
        return hi;
    }
  }

  String get appTitle => _pick(
        'वाहन किराया एवं मशीनरी मैनेजमेंट',
        'વાહન ભાડું અને મશીનરી મેનેજમેન્ટ',
        'Vehicle & Machinery Manager',
      );

  // Auth
  String get login => _pick('लॉगिन करें', 'લોગિન કરો', 'Login');
  String get mobileOrEmail => _pick('मोबाइल नंबर या ईमेल', 'મોબાઇલ નંબર અથવા ઈમેલ', 'Mobile or Email');
  String get password => _pick('पासवर्ड / पिन', 'પાસવર્ડ / પિન', 'Password / PIN');
  String get forgotPassword => _pick('पासवर्ड भूल गए?', 'પાસવર્ડ ભૂલી ગયા?', 'Forgot Password?');
  String get logout => _pick('लॉग आउट', 'લોગ આઉટ', 'Logout');
  String get rememberLogin => _pick('लॉगिन याद रखें', 'લોગિન યાદ રાખો', 'Remember Login');

  // Navigation - Admin
  String get dashboard => _pick('डैशबोर्ड', 'ડેશબોર્ડ', 'Dashboard');
  String get vehicles => _pick('वाहन / मशीन', 'વાહન / મશીન', 'Vehicles');
  String get rent => _pick('किराया (Income)', 'ભાડું (Income)', 'Rent');
  String get liveTimer => _pick('लाइव टाइमर', 'લાઇવ ટાઇમર', 'Live Timer');
  String get expenses => _pick('खर्च (Expense)', 'ખર્ચ (Expense)', 'Expenses');
  String get drivers => _pick('ड्राइवर एवं टीम', 'ડ્રાઈવર અને ટીમ', 'Drivers');
  String get parties => _pick('पार्टी खाता', 'પાર્ટી ખાતું', 'Parties');
  String get service => _pick('सर्विस / रीडिंग', 'સર્વિસ / રીડિંગ', 'Service');
  String get creditParts => _pick('उधार पार्ट्स', 'ઉધાર પાર્ટ્સ', 'Credit Parts');
  String get reports => _pick('रिपोर्ट्स व PDF', 'રિપોર્ટ્સ અને PDF', 'Reports');
  String get settings => _pick('सेटिंग्स', 'સેટિંગ્સ', 'Settings');

  // Navigation - Driver Bottom Tabs (EXACTLY 4)
  String get driverHome => _pick('होम', 'હોમ', 'Home');
  String get myWork => _pick('मेरा काम', 'મારું કામ', 'My Work');
  String get spareParts => _pick('स्पेयर पार्ट्स', 'સ્પેર પાર્ટ્સ', 'Spare Parts');
  String get profile => _pick('प्रोफाइल', 'પ્રોફાઇલ', 'Profile');

  // Driver Actions
  String get startWork => _pick('काम शुरू करें', 'કામ શરૂ કરો', 'START WORK');
  String get stopWork => _pick('काम बंद करें', 'કામ બંધ કરો', 'STOP WORK');
  String get workStartedAudio => _pick('काम शुरू हो गया है।', 'કામ શરૂ થઈ ગયું છે.', 'Work has started.');
  String get workCompletedAudio => _pick('काम पूरा हो गया है।', 'કામ પૂરું થઈ ગયું છે.', 'Work is completed.');
  String get workCompletedTitle => _pick('काम पूरा हो गया!', 'કામ પૂરું થઈ ગયું!', 'Work Completed!');
  String get todayHours => _pick('आज के कुल घंटे', 'આજના કુલ કલાક', "Today's Hours");
  String get todayTrips => _pick('आज के कुल फेरे', 'આજના કુલ ફેરા', "Today's Trips");
  String get runningTime => _pick('चल रहा समय', 'ચાલતો સમય', 'Running Time');
  String get lastWork => _pick('पिछला काम', 'છેલ્લું કામ', 'Last Work');
  String get online => _pick('ऑनलाइन', 'ઓનલાઇન', 'Online');
  String get offline => _pick('ऑफलाइन (ऑटो-सिंक)', 'ઓફલાઇન (ઓટો-સિંક)', 'Offline (Auto-Sync)');

  // Dashboard cards
  String get todayIncome => _pick('आज की कमाई', 'આજની કમાણી', "Today's Income");
  String get monthIncome => _pick('इस महीने की कमाई', 'આ મહિનાની કમાણી', "Month's Income");
  String get totalExpenses => _pick('कुल खर्च', 'કુલ ખર્ચ', 'Total Expenses');
  String get pendingPayments => _pick('बकाया रकम', 'બાકી રકમ', 'Pending Payments');
  String get salaryPending => _pick('ड्राइवर सैलरी बकाया', 'ડ્રાઈવર પગાર બાકી', 'Driver Salary Pending');
  String get totalVehicles => _pick('कुल वाहन', 'કુલ વાહનો', 'Total Vehicles');
  String get runningVehicles => _pick('चल रहे वाहन', 'ચાલુ વાહનો', 'Running');
  String get availableVehicles => _pick('उपलब्ध वाहन', 'ઉપલબ્ધ વાહનો', 'Available');
  String get serviceDue => _pick('सर्विस बाकी', 'સર્વિસ બાકી', 'Service Due');

  // Common
  String get save => _pick('सेव करें', 'સેવ કરો', 'Save');
  String get cancel => _pick('रद्द करें', 'રદ કરો', 'Cancel');
  String get edit => _pick('संपादित करें', 'એડિટ કરો', 'Edit');
  String get delete => _pick('हटाएं', 'કાઢી નાખો', 'Delete');
  String get search => _pick('खोजें...', 'શોધો...', 'Search...');
  String get voiceSearch => _pick('बोलकर खोजें', 'બોલીને શોધો', 'Voice Search');
  String get add => _pick('जोड़ें', 'ઉમેરો', 'Add');
  String get refresh => _pick('रिफ्रेश', 'રિફ્રેશ', 'Refresh');
  String get confirm => _pick('पुष्टि करें', 'ખાતરી કરો', 'Confirm');
  String get noData => _pick('कोई रिकॉर्ड नहीं मिला', 'કોઈ રેકોર્ડ મળ્યો નથી', 'No records found');
  String get quickActions => _pick('त्वरित कार्य', 'ઝડપી કાર્યો', 'Quick Actions');
  String get syncNow => _pick('अभी सिंक करें', 'હવે સિંક કરો', 'Sync Now');
}
