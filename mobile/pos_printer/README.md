# POS Thermal Printer (Android print-service plugin)

The Q3I / k80_bsp POS terminals have a built-in 58 mm thermal printer that is
only exposed through the privileged iPOS AIDL service
(`com.iposprinter.iposprinterservice`, the same service used by the device's
Hardware Manager → Printer Test). Chrome and websites cannot see that service:
Chrome only sees Android PrintServices and web pages only see Web
Bluetooth/USB/Serial devices.

This app implements an Android `PrintService` that forwards print jobs to the
built-in iPOS printer (384 dots wide, 58 mm paper). After installation the
printer appears in Chrome's / Android's print destination list as
**POS Thermal Printer**.

## Build

Requires Android SDK build-tools + platform jar and JDK 8+ (JDK 21 works).

```bash
cd mobile/pos_printer
./build.sh
```

Output: `build/pos-printer.apk`.

## Install on the POS device

```bash
adb -s JP2609170148 install -r mobile/pos_printer/build/pos-printer.apk
```

Open **POS Thermal Printer** once to check printer status, then print from
Chrome and pick **POS Thermal Printer** in the print dialog.
