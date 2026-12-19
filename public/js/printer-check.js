(function () {
    'use strict';

    if (window.PrinterCheck) {
        return;
    }

    var config = window.PRINTER_CHECK_CONFIG || {};
    var T = Object.assign(
        {
            title: 'Check printer connection',
            subtitle: 'Please make sure a printer is connected to this device before printing or saving the PDF.',
            checking: 'Checking connected printers…',
            detected: 'Printer detected',
            androidDetected: 'Android print dialog available',
            androidHint:
                'Tap Continue to print, then choose “POS Thermal Printer” in the Android print dialog. On a POS terminal this prints to the built-in 58mm printer.',
            notDetected: 'No printer detected automatically',
            detectedHint: 'A connected device was found. You can continue to print.',
            notDetectedHint:
                'Bluetooth is not connected and no USB/serial printer was detected. Your browser cannot see printers installed in your operating system, so check your system printer and continue if it is ready.',
            bluetooth: 'Bluetooth printer',
            bluetoothConnected: 'Connected',
            bluetoothDisconnected: 'Not connected',
            bluetoothNone: 'No Bluetooth printer connected through this browser',
            bluetoothUnsupported:
                'Web Bluetooth is not available in this browser. Use Chrome, Edge or Opera over HTTPS (Android or desktop).',
            bluetoothInsecure: 'Bluetooth check needs a secure connection (HTTPS).',
            bluetoothOff: 'Bluetooth is turned off or unavailable on this device.',
            bluetoothExplanation:
                'Only Bluetooth devices permitted in this browser can be detected. Bluetooth Classic (SPP) printers may not appear.',
            connectBluetooth: 'Search / connect Bluetooth printer',
            connecting: 'Connecting…',
            connect: 'Connect',
            usbSerial: 'USB / serial printer',
            usbSerialNone: 'No authorized USB or serial device detected',
            usbSerialUnsupported: 'USB/serial detection is not available in this browser.',
            usbSerialFound: 'Authorized device detected',
            systemPrinter: 'System printer (Wi-Fi, USB or OS-paired Bluetooth)',
            systemPrinterHint:
                'For security, websites cannot list or query printers installed on your device. Make sure it is powered on and connected in your system printer settings.',
            manualCheck: 'Check manually',
            continuePrint: 'Continue to print',
            continueAnyway: 'Continue anyway',
            cancel: 'Cancel',
            recheck: 'Recheck',
            permissionDenied: 'Permission was cancelled or denied.',
            connectFailed: 'Could not connect to the Bluetooth device.',
            connectSuccess: 'Bluetooth printer connected.',
            close: 'Close',
        },
        config.strings || {}
    );

    // ---------------------------------------------------------------------
    // URL / element detection
    // ---------------------------------------------------------------------

    function parseUrl(url) {
        try {
            return new URL(url, window.location.href);
        } catch (e) {
            return null;
        }
    }

    function isPrintPath(path) {
        if (!path) {
            return false;
        }
        var p = path.replace(/\/+$/, '').toLowerCase();
        return (
            /(^|\/)(print|print-report|print_report)(\/|$)/.test(p) ||
            /(^|\/)pdf(\/|$)/.test(p) ||
            /\.pdf$/.test(p) ||
            /(^|\/)receipt(\/|$)/.test(p) ||
            /(^|\/)manifest\/print(\/|$)/.test(p)
        );
    }

    /**
     * Decide whether a URL points to a print / PDF / receipt endpoint.
     *
     * context:
     *   kind: 'link' | 'blank-link' | 'form' | 'open'
     *   method: form method (default 'get')
     */
    function isPrintUrl(url, context) {
        var u = parseUrl(url);
        if (!u) {
            return false;
        }
        if (u.protocol !== 'http:' && u.protocol !== 'https:' && u.protocol !== 'blob:') {
            return false;
        }
        if (u.protocol !== 'blob:' && u.origin !== window.location.origin) {
            return false;
        }

        var kind = (context && context.kind) || 'link';
        var path = u.pathname || '';

        if (isPrintPath(path)) {
            return true;
        }
        if (u.searchParams && (u.searchParams.get('print') === '1' || u.searchParams.get('print') === 'true')) {
            return true;
        }

        // Manifest endpoints return a PDF when posted from the print forms
        // (or opened with target="_blank"), but some GET links open the
        // manifest page itself, so don't gate those.
        if (/(^|\/)manifest(\/|$)/.test(path.replace(/\/+$/, '').toLowerCase())) {
            if (kind === 'form') {
                return (
                    (context && context.targetBlank) ||
                    ((context && context.method) || 'get').toLowerCase() === 'post'
                );
            }
            if (kind === 'blank-link') {
                return true;
            }
        }

        return false;
    }

    function linkIsPrint(anchor) {
        if (anchor.hasAttribute('data-printer-check-ignore')) {
            return false;
        }
        if (anchor.hasAttribute('data-printer-check')) {
            return true;
        }
        var href = (anchor.getAttribute('href') || '').trim();
        if (!href || href.charAt(0) === '#' || /^javascript:/i.test(href)) {
            return false;
        }
        var target = (anchor.getAttribute('target') || '').toLowerCase();
        return isPrintUrl(href, { kind: target === '_blank' ? 'blank-link' : 'link' });
    }

    function formIsPrint(form) {
        if (form.hasAttribute('data-printer-check-ignore')) {
            return false;
        }
        if (form.hasAttribute('data-printer-check')) {
            return true;
        }
        var action = form.getAttribute('action') || window.location.href;
        var method = (form.getAttribute('method') || 'get').toLowerCase();
        var target = (form.getAttribute('target') || '').toLowerCase();
        return isPrintUrl(action, {
            kind: 'form',
            method: method,
            targetBlank: target === '_blank',
        });
    }

    // ---------------------------------------------------------------------
    // Detection
    // ---------------------------------------------------------------------

    function detectPrinters() {
        var result = {
            android: {
                isAndroid: /Android/i.test((navigator && navigator.userAgent) || ''),
            },
            bluetooth: {
                supported: !!navigator.bluetooth,
                secure: window.isSecureContext !== false,
                available: false,
                devices: [],
                error: null,
            },
            usb: {
                supported: !!(navigator.usb && typeof navigator.usb.getDevices === 'function'),
                devices: [],
                error: null,
            },
            serial: {
                supported: !!(navigator.serial && typeof navigator.serial.getDevices === 'function'),
                devices: [],
                error: null,
            },
        };

        var tasks = [];

        if (navigator.bluetooth) {
            if (typeof navigator.bluetooth.getAvailability === 'function') {
                tasks.push(
                    navigator.bluetooth
                        .getAvailability()
                        .then(function (available) {
                            result.bluetooth.available = !!available;
                        })
                        .catch(function (err) {
                            result.bluetooth.available = false;
                            result.bluetooth.error = (err && err.message) || String(err);
                        })
                );
            } else {
                result.bluetooth.available = true;
            }

            if (typeof navigator.bluetooth.getDevices === 'function') {
                tasks.push(
                    navigator.bluetooth
                        .getDevices()
                        .then(function (devices) {
                            result.bluetooth.devices = (devices || []).map(function (device) {
                                return {
                                    id: device.id,
                                    name: device.name || 'Bluetooth printer',
                                    connected: !!(device.gatt && device.gatt.connected),
                                    device: device,
                                };
                            });
                        })
                        .catch(function (err) {
                            result.bluetooth.error = (err && err.message) || String(err);
                        })
                );
            }
        }

        if (result.usb.supported) {
            tasks.push(
                navigator.usb
                    .getDevices()
                    .then(function (devices) {
                        result.usb.devices = (devices || []).map(function (device) {
                            var label =
                                device.productName ||
                                device.manufacturerName ||
                                'USB device ' +
                                    (device.vendorId != null
                                        ? '0x' + Number(device.vendorId).toString(16)
                                        : '');
                            return { name: label.trim() || 'USB device' };
                        });
                    })
                    .catch(function (err) {
                        result.usb.error = (err && err.message) || String(err);
                    })
            );
        }

        if (result.serial.supported) {
            tasks.push(
                navigator.serial
                    .getDevices()
                    .then(function (devices) {
                        result.serial.devices = (devices || []).map(function () {
                            return { name: 'Serial device' };
                        });
                    })
                    .catch(function (err) {
                        result.serial.error = (err && err.message) || String(err);
                    })
            );
        }

        return Promise.all(tasks).then(function () {
            return result;
        });
    }

    function hasConnectedBluetooth(result) {
        return !!(result && result.bluetooth.devices.some(function (d) {
            return d.connected;
        }));
    }

    function hasUsbOrSerial(result) {
        return !!(
            result &&
            ((result.usb.devices && result.usb.devices.length) ||
                (result.serial.devices && result.serial.devices.length))
        );
    }

    // ---------------------------------------------------------------------
    // Modal UI
    // ---------------------------------------------------------------------

    var overlay = null;
    var els = {};
    var currentAction = null;
    var lastResult = null;
    var modalOpen = false;
    var detectSeq = 0;
    var btNotice = null; // { type: 'error' | 'success', text: string }
    var previousBodyOverflow = '';

    function ensureModal() {
        if (overlay) {
            return;
        }

        var style = document.createElement('style');
        style.id = 'printer-check-styles';
        style.textContent = [
            '#printer-check-overlay{position:fixed;inset:0;z-index:2147483000;display:none;align-items:center;justify-content:center;padding:16px;background:rgba(15,23,42,.62);-webkit-backdrop-filter:blur(3px);backdrop-filter:blur(3px);font-family:system-ui,-apple-system,"Segoe UI",Roboto,Arial,sans-serif;color:#0f172a;box-sizing:border-box}',
            '#printer-check-overlay *,#printer-check-overlay *::before,#printer-check-overlay *::after{box-sizing:border-box}',
            '#printer-check-overlay.pc-open{display:flex}',
            '#printer-check-dialog{width:100%;max-width:560px;max-height:92vh;background:#fff;border-radius:16px;box-shadow:0 24px 70px rgba(0,0,0,.35);display:flex;flex-direction:column;overflow:hidden;outline:none}',
            '.pc-head{display:flex;align-items:flex-start;gap:12px;padding:18px 20px 14px;border-bottom:1px solid #e2e8f0}',
            '.pc-head-icon{flex:0 0 auto;width:40px;height:40px;border-radius:10px;background:#eff6ff;color:#2563eb;display:flex;align-items:center;justify-content:center}',
            '.pc-title{margin:0;font-size:17px;font-weight:700;line-height:1.3}',
            '.pc-subtitle{margin:3px 0 0;font-size:13px;line-height:1.45;color:#64748b}',
            '.pc-close{margin-left:auto;flex:0 0 auto;width:32px;height:32px;border:none;border-radius:8px;background:transparent;color:#64748b;font-size:22px;line-height:1;cursor:pointer}',
            '.pc-close:hover{background:#f1f5f9;color:#0f172a}',
            '.pc-body{padding:16px 20px;overflow-y:auto;display:flex;flex-direction:column;gap:12px}',
            '.pc-summary{display:flex;gap:10px;align-items:flex-start;padding:12px 14px;border-radius:12px;border:1px solid #e2e8f0;background:#f8fafc}',
            '.pc-summary--ok{background:#f0fdf4;border-color:#bbf7d0;color:#166534}',
            '.pc-summary--warn{background:#fffbeb;border-color:#fde68a;color:#92400e}',
            '.pc-summary-icon{flex:0 0 auto;width:20px;height:20px;margin-top:1px}',
            '.pc-summary-title{margin:0;font-size:14px;font-weight:700;line-height:1.35}',
            '.pc-summary-text{margin:3px 0 0;font-size:12.5px;line-height:1.45;opacity:.92}',
            '.pc-row{border:1px solid #e2e8f0;border-radius:12px;padding:12px 14px;display:flex;flex-direction:column;gap:8px}',
            '.pc-row-head{display:flex;align-items:center;gap:8px;justify-content:space-between}',
            '.pc-row-name{font-size:13.5px;font-weight:700;display:flex;align-items:center;gap:8px;min-width:0}',
            '.pc-badge{flex:0 0 auto;font-size:11px;font-weight:700;padding:3px 8px;border-radius:999px;white-space:nowrap}',
            '.pc-badge--ok{background:#dcfce7;color:#166534}',
            '.pc-badge--warn{background:#fef3c7;color:#92400e}',
            '.pc-badge--muted{background:#f1f5f9;color:#475569}',
            '.pc-detail{margin:0;font-size:12.5px;line-height:1.45;color:#475569}',
            '.pc-hint{margin:0;font-size:11.5px;line-height:1.45;color:#64748b}',
            '.pc-devices{display:flex;flex-direction:column;gap:6px}',
            '.pc-device{display:flex;align-items:center;gap:8px;justify-content:space-between;background:#f8fafc;border:1px solid #e2e8f0;border-radius:8px;padding:7px 9px;font-size:12.5px}',
            '.pc-device-name{font-weight:600;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}',
            '.pc-device-actions{display:flex;align-items:center;gap:6px;flex:0 0 auto}',
            '.pc-mini-btn{border:1px solid #cbd5e1;background:#fff;color:#0f172a;border-radius:7px;padding:4px 9px;font-size:12px;font-weight:600;cursor:pointer}',
            '.pc-mini-btn:hover{background:#f1f5f9}',
            '.pc-mini-btn:disabled{opacity:.55;cursor:default}',
            '.pc-btn{border:1px solid #cbd5e1;background:#fff;color:#0f172a;border-radius:9px;padding:8px 14px;font-size:13px;font-weight:600;cursor:pointer;line-height:1.2}',
            '.pc-btn:hover{background:#f8fafc}',
            '.pc-btn:disabled{opacity:.55;cursor:default}',
            '.pc-btn--primary{background:#2563eb;border-color:#2563eb;color:#fff}',
            '.pc-btn--primary:hover{background:#1d4ed8}',
            '.pc-btn--warn{background:#d97706;border-color:#d97706;color:#fff}',
            '.pc-btn--warn:hover{background:#b45309}',
            '.pc-btn--wide{width:100%}',
            '.pc-error{margin:0;font-size:12px;line-height:1.4;color:#b91c1c;background:#fef2f2;border:1px solid #fecaca;border-radius:8px;padding:7px 9px}',
            '.pc-success{margin:0;font-size:12px;line-height:1.4;color:#166534;background:#f0fdf4;border:1px solid #bbf7d0;border-radius:8px;padding:7px 9px}',
            '.pc-foot{display:flex;flex-wrap:wrap;align-items:center;gap:8px;justify-content:flex-end;padding:12px 20px 16px;border-top:1px solid #e2e8f0;background:#f8fafc}',
            '.pc-foot-spacer{flex:1 1 auto}',
            '.pc-spinner{width:16px;height:16px;border:2px solid currentColor;border-right-color:transparent;border-radius:50%;display:inline-block;vertical-align:-3px;margin-right:6px;animation:pc-spin .7s linear infinite}',
            '@keyframes pc-spin{to{transform:rotate(360deg)}}',
            '@media (max-width:520px){.pc-head{padding:14px 14px 12px}.pc-body{padding:12px 14px}.pc-foot{padding:10px 14px 14px}.pc-foot .pc-btn{flex:1 1 auto}}',
        ].join('');
        document.head.appendChild(style);

        overlay = document.createElement('div');
        overlay.id = 'printer-check-overlay';
        overlay.setAttribute('aria-hidden', 'true');
        overlay.innerHTML =
            '<div id="printer-check-dialog" role="dialog" aria-modal="true" aria-labelledby="printer-check-title" tabindex="-1">' +
            '  <div class="pc-head">' +
            '    <div class="pc-head-icon" aria-hidden="true">' +
            '      <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 6 2 18 2 18 9"></polyline><path d="M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2"></path><rect x="6" y="14" width="12" height="8"></rect></svg>' +
            '    </div>' +
            '    <div>' +
            '      <h2 class="pc-title" id="printer-check-title"></h2>' +
            '      <p class="pc-subtitle" id="printer-check-subtitle"></p>' +
            '    </div>' +
            '    <button type="button" class="pc-close" id="pc-close" aria-label="Close">&times;</button>' +
            '  </div>' +
            '  <div class="pc-body">' +
            '    <div class="pc-summary" id="pc-summary">' +
            '      <div class="pc-summary-icon" id="pc-summary-icon" aria-hidden="true"></div>' +
            '      <div>' +
            '        <p class="pc-summary-title" id="pc-summary-title"></p>' +
            '        <p class="pc-summary-text" id="pc-summary-text"></p>' +
            '      </div>' +
            '    </div>' +
            '    <div class="pc-row">' +
            '      <div class="pc-row-head">' +
            '        <div class="pc-row-name"><span aria-hidden="true">&#128246;</span><span id="pc-bt-name"></span></div>' +
            '        <span class="pc-badge pc-badge--muted" id="pc-bt-badge"></span>' +
            '      </div>' +
            '      <p class="pc-detail" id="pc-bt-detail"></p>' +
            '      <div class="pc-devices" id="pc-bt-devices"></div>' +
            '      <p class="pc-hint" id="pc-bt-hint"></p>' +
            '      <p class="pc-error" id="pc-bt-notice" hidden></p>' +
            '      <button type="button" class="pc-btn pc-btn--wide" id="pc-bt-connect"></button>' +
            '    </div>' +
            '    <div class="pc-row">' +
            '      <div class="pc-row-head">' +
            '        <div class="pc-row-name"><span aria-hidden="true">&#128268;</span><span id="pc-usb-name"></span></div>' +
            '        <span class="pc-badge pc-badge--muted" id="pc-usb-badge"></span>' +
            '      </div>' +
            '      <p class="pc-detail" id="pc-usb-detail"></p>' +
            '      <div class="pc-devices" id="pc-usb-devices"></div>' +
            '    </div>' +
            '    <div class="pc-row">' +
            '      <div class="pc-row-head">' +
            '        <div class="pc-row-name"><span aria-hidden="true">&#128421;</span><span id="pc-system-name"></span></div>' +
            '        <span class="pc-badge pc-badge--warn" id="pc-system-badge"></span>' +
            '      </div>' +
            '      <p class="pc-hint" id="pc-system-hint"></p>' +
            '    </div>' +
            '  </div>' +
            '  <div class="pc-foot">' +
            '    <button type="button" class="pc-btn" id="pc-cancel"></button>' +
            '    <span class="pc-foot-spacer"></span>' +
            '    <button type="button" class="pc-btn" id="pc-recheck"></button>' +
            '    <button type="button" class="pc-btn pc-btn--primary" id="pc-continue"></button>' +
            '  </div>' +
            '</div>';
        document.body.appendChild(overlay);

        els = {
            dialog: overlay.querySelector('#printer-check-dialog'),
            close: overlay.querySelector('#pc-close'),
            summary: overlay.querySelector('#pc-summary'),
            summaryIcon: overlay.querySelector('#pc-summary-icon'),
            summaryTitle: overlay.querySelector('#pc-summary-title'),
            summaryText: overlay.querySelector('#pc-summary-text'),
            btName: overlay.querySelector('#pc-bt-name'),
            btBadge: overlay.querySelector('#pc-bt-badge'),
            btDetail: overlay.querySelector('#pc-bt-detail'),
            btDevices: overlay.querySelector('#pc-bt-devices'),
            btHint: overlay.querySelector('#pc-bt-hint'),
            btNotice: overlay.querySelector('#pc-bt-notice'),
            btConnect: overlay.querySelector('#pc-bt-connect'),
            usbName: overlay.querySelector('#pc-usb-name'),
            usbBadge: overlay.querySelector('#pc-usb-badge'),
            usbDetail: overlay.querySelector('#pc-usb-detail'),
            usbDevices: overlay.querySelector('#pc-usb-devices'),
            systemName: overlay.querySelector('#pc-system-name'),
            systemBadge: overlay.querySelector('#pc-system-badge'),
            systemHint: overlay.querySelector('#pc-system-hint'),
            cancel: overlay.querySelector('#pc-cancel'),
            recheck: overlay.querySelector('#pc-recheck'),
            continueBtn: overlay.querySelector('#pc-continue'),
        };

        overlay.querySelector('#printer-check-title').textContent = T.title;
        overlay.querySelector('#printer-check-subtitle').textContent = T.subtitle;
        els.close.setAttribute('aria-label', T.close);
        els.btName.textContent = T.bluetooth;
        els.btHint.textContent = T.bluetoothExplanation;
        els.usbName.textContent = T.usbSerial;
        els.systemName.textContent = T.systemPrinter;
        els.systemBadge.textContent = T.manualCheck;
        els.systemHint.textContent = T.systemPrinterHint;
        els.cancel.textContent = T.cancel;
        els.recheck.textContent = T.recheck;
        els.btConnect.textContent = T.connectBluetooth;

        els.close.addEventListener('click', cancelModal);
        els.cancel.addEventListener('click', cancelModal);
        els.recheck.addEventListener('click', function () {
            btNotice = null;
            runDetection();
        });
        els.continueBtn.addEventListener('click', confirmModal);
        els.btConnect.addEventListener('click', connectNewBluetooth);
        overlay.addEventListener('click', function (e) {
            if (e.target === overlay) {
                cancelModal();
            }
        });
        document.addEventListener('keydown', function (e) {
            if (!modalOpen) {
                return;
            }
            if (e.key === 'Escape') {
                e.preventDefault();
                cancelModal();
                return;
            }
            if (e.key === 'Tab') {
                trapFocus(e);
            }
        });
    }

    function trapFocus(e) {
        if (!els.dialog) {
            return;
        }
        var focusable = Array.prototype.slice.call(
            els.dialog.querySelectorAll(
                'button:not([disabled]):not([hidden]), [href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])'
            )
        ).filter(function (el) {
            return el.offsetParent !== null || el === document.activeElement;
        });
        if (!focusable.length) {
            e.preventDefault();
            els.dialog.focus();
            return;
        }
        var first = focusable[0];
        var last = focusable[focusable.length - 1];
        if (e.shiftKey) {
            if (document.activeElement === first || document.activeElement === els.dialog) {
                e.preventDefault();
                last.focus();
            }
        } else if (document.activeElement === last) {
            e.preventDefault();
            first.focus();
        }
    }

    function setSummary(kind, title, text, spinner) {
        els.summary.classList.toggle('pc-summary--ok', kind === 'ok');
        els.summary.classList.toggle('pc-summary--warn', kind === 'warn');
        els.summaryIcon.innerHTML =
            '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">' +
            (kind === 'ok'
                ? '<path d="M20 6 9 17l-5-5"></path>'
                : kind === 'warn'
                  ? '<path d="M10.29 3.86 1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z"></path><line x1="12" y1="9" x2="12" y2="13"></line><line x1="12" y1="17" x2="12.01" y2="17"></line>'
                  : '<circle cx="12" cy="12" r="9"></circle>') +
            '</svg>';
        if (spinner) {
            els.summaryIcon.innerHTML = '<span class="pc-spinner"></span>';
        }
        els.summaryTitle.textContent = title;
        els.summaryText.textContent = text;
    }

    function setBadge(el, kind, text) {
        el.className = 'pc-badge pc-badge--' + kind;
        el.textContent = text;
    }

    function renderDevices(container, devices, isBluetooth) {
        container.innerHTML = '';
        devices.forEach(function (dev) {
            var row = document.createElement('div');
            row.className = 'pc-device';

            var name = document.createElement('span');
            name.className = 'pc-device-name';
            name.textContent = dev.name;
            name.title = dev.name;
            row.appendChild(name);

            var actions = document.createElement('span');
            actions.className = 'pc-device-actions';

            if (isBluetooth) {
                var badge = document.createElement('span');
                badge.className = 'pc-badge ' + (dev.connected ? 'pc-badge--ok' : 'pc-badge--muted');
                badge.textContent = dev.connected ? T.bluetoothConnected : T.bluetoothDisconnected;
                actions.appendChild(badge);

                if (!dev.connected && dev.device && dev.device.gatt) {
                    var btn = document.createElement('button');
                    btn.type = 'button';
                    btn.className = 'pc-mini-btn';
                    btn.textContent = T.connect;
                    btn.addEventListener('click', function () {
                        connectKnownDevice(dev.device, btn);
                    });
                    actions.appendChild(btn);
                }
            }

            row.appendChild(actions);
            container.appendChild(row);
        });
    }

    function showBtNotice(type, text) {
        if (!text) {
            els.btNotice.hidden = true;
            els.btNotice.textContent = '';
            return;
        }
        els.btNotice.hidden = false;
        els.btNotice.className = type === 'success' ? 'pc-success' : 'pc-error';
        els.btNotice.textContent = text;
    }

    function renderResult(result) {
        var btOk = hasConnectedBluetooth(result);
        var usbOk = hasUsbOrSerial(result);
        var detected = btOk || usbOk;
        var isAndroid = !!(result && result.android && result.android.isAndroid);

        if (isAndroid) {
            setSummary('ok', T.androidDetected, T.androidHint, false);
        } else if (detected) {
            setSummary('ok', T.detected, T.detectedHint, false);
        } else {
            setSummary('warn', T.notDetected, T.notDetectedHint, false);
        }

        // Bluetooth row
        var bt = result.bluetooth;
        if (!bt.secure) {
            setBadge(els.btBadge, 'warn', 'HTTPS');
            els.btDetail.textContent = T.bluetoothInsecure;
            els.btConnect.style.display = 'none';
        } else if (!bt.supported) {
            setBadge(els.btBadge, 'muted', T.bluetoothDisconnected);
            els.btDetail.textContent = T.bluetoothUnsupported;
            els.btConnect.style.display = 'none';
        } else if (!bt.available) {
            setBadge(els.btBadge, 'warn', T.bluetoothDisconnected);
            els.btDetail.textContent = T.bluetoothOff;
            els.btConnect.style.display = '';
            els.btConnect.disabled = true;
        } else if (btOk) {
            setBadge(els.btBadge, 'ok', T.bluetoothConnected);
            els.btDetail.textContent =
                bt.devices.length === 1
                    ? bt.devices[0].name + ' — ' + T.bluetoothConnected
                    : T.bluetoothConnected;
            els.btConnect.style.display = '';
            els.btConnect.disabled = false;
        } else if (bt.devices.length) {
            setBadge(els.btBadge, 'warn', T.bluetoothDisconnected);
            els.btDetail.textContent = T.bluetoothDisconnected;
            els.btConnect.style.display = '';
            els.btConnect.disabled = false;
        } else {
            setBadge(els.btBadge, 'warn', T.bluetoothDisconnected);
            els.btDetail.textContent = T.bluetoothNone;
            els.btConnect.style.display = '';
            els.btConnect.disabled = false;
        }
        renderDevices(els.btDevices, bt.devices, true);
        if (btNotice) {
            showBtNotice(btNotice.type, btNotice.text);
        } else {
            showBtNotice(null, null);
        }

        // USB / serial row
        var usbDevices = result.usb.devices || [];
        var serialDevices = result.serial.devices || [];
        var allUsb = usbDevices.concat(serialDevices);
        if (!result.usb.supported && !result.serial.supported) {
            setBadge(els.usbBadge, 'muted', '—');
            els.usbDetail.textContent = T.usbSerialUnsupported;
            renderDevices(els.usbDevices, [], false);
        } else if (allUsb.length) {
            setBadge(els.usbBadge, 'ok', T.usbSerialFound);
            els.usbDetail.textContent = T.usbSerialFound;
            renderDevices(els.usbDevices, allUsb, false);
        } else {
            setBadge(els.usbBadge, 'muted', '—');
            els.usbDetail.textContent = T.usbSerialNone;
            renderDevices(els.usbDevices, [], false);
        }

        els.continueBtn.textContent = detected || isAndroid ? T.continuePrint : T.continueAnyway;
        els.continueBtn.className = 'pc-btn ' + (detected || isAndroid ? 'pc-btn--primary' : 'pc-btn--warn');
    }

    function runDetection() {
        var seq = ++detectSeq;
        setSummary('loading', T.checking, '', true);
        els.continueBtn.disabled = true;
        els.recheck.disabled = true;
        els.btConnect.disabled = true;

        detectPrinters()
            .then(function (result) {
                if (seq !== detectSeq) {
                    return;
                }
                lastResult = result;
                if (modalOpen) {
                    renderResult(result);
                    els.continueBtn.disabled = false;
                    els.recheck.disabled = false;
                }
            })
            .catch(function () {
                if (seq !== detectSeq) {
                    return;
                }
                if (modalOpen) {
                    renderResult({
                        bluetooth: { supported: false, secure: window.isSecureContext !== false, devices: [], available: false },
                        usb: { supported: false, devices: [] },
                        serial: { supported: false, devices: [] },
                    });
                    els.continueBtn.disabled = false;
                    els.recheck.disabled = false;
                }
            });
    }

    function connectKnownDevice(device, button) {
        if (!device || !device.gatt) {
            return;
        }
        button.disabled = true;
        button.textContent = T.connecting;
        btNotice = null;
        device.gatt
            .connect()
            .then(function () {
                btNotice = { type: 'success', text: T.connectSuccess };
            })
            .catch(function (err) {
                btNotice = {
                    type: 'error',
                    text: T.connectFailed + (err && err.message ? ' (' + err.message + ')' : ''),
                };
            })
            .then(function () {
                return runDetection();
            });
    }

    function connectNewBluetooth() {
        if (!navigator.bluetooth || typeof navigator.bluetooth.requestDevice !== 'function') {
            renderResult(lastResult || { bluetooth: { supported: false, secure: true, devices: [], available: false }, usb: { supported: false, devices: [] }, serial: { supported: false, devices: [] } });
            return;
        }
        btNotice = null;
        els.btConnect.disabled = true;
        els.btConnect.textContent = T.connecting;

        navigator.bluetooth
            .requestDevice({
                acceptAllDevices: true,
                optionalServices: [0x1800, 0x180a, 0x18f0],
            })
            .then(function (device) {
                if (!device.gatt) {
                    btNotice = { type: 'error', text: T.connectFailed };
                    return;
                }
                if (device.gatt.connected) {
                    btNotice = { type: 'success', text: T.connectSuccess };
                    return;
                }
                return device.gatt.connect().then(
                    function () {
                        btNotice = { type: 'success', text: T.connectSuccess };
                    },
                    function (err) {
                        btNotice = {
                            type: 'error',
                            text: T.connectFailed + (err && err.message ? ' (' + err.message + ')' : ''),
                        };
                    }
                );
            })
            .catch(function (err) {
                if (err && (err.name === 'NotFoundError' || err.name === 'AbortError')) {
                    btNotice = { type: 'error', text: T.permissionDenied };
                } else {
                    btNotice = {
                        type: 'error',
                        text: (err && err.message) || T.connectFailed,
                    };
                }
            })
            .then(function () {
                els.btConnect.textContent = T.connectBluetooth;
                return runDetection();
            });
    }

    // ---------------------------------------------------------------------
    // Modal open / close / confirm
    // ---------------------------------------------------------------------

    function openModal() {
        ensureModal();
        if (!modalOpen) {
            modalOpen = true;
            previousBodyOverflow = document.documentElement.style.overflow;
            document.documentElement.style.overflow = 'hidden';
            overlay.classList.add('pc-open');
            overlay.setAttribute('aria-hidden', 'false');
        }
        btNotice = null;
        runDetection();
        window.setTimeout(function () {
            if (modalOpen && els.dialog) {
                els.continueBtn.focus();
            }
        }, 0);
    }

    function closeModal() {
        if (!overlay || !modalOpen) {
            return;
        }
        modalOpen = false;
        overlay.classList.remove('pc-open');
        overlay.setAttribute('aria-hidden', 'true');
        document.documentElement.style.overflow = previousBodyOverflow;
    }

    function cancelModal() {
        currentAction = null;
        closeModal();
    }

    function confirmModal() {
        var action = currentAction;
        currentAction = null;
        closeModal();
        if (typeof action === 'function') {
            action();
        }
    }

    function guard(action) {
        currentAction = action;
        openModal();
    }

    // ---------------------------------------------------------------------
    // Intercept print / PDF actions
    // ---------------------------------------------------------------------

    var anchorBypass = new WeakSet();
    var formBypass = new WeakSet();
    var windowOpenBypass = false;
    var printBypass = false;

    var nativeFormSubmit = HTMLFormElement.prototype.submit;
    var nativeWindowOpen = window.open;
    var nativeWindowPrint = window.print;

    document.addEventListener(
        'click',
        function (e) {
            if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) {
                return;
            }
            var target = e.target;
            var anchor = target && target.closest ? target.closest('a[href]') : null;
            if (!anchor) {
                return;
            }
            if (anchorBypass.has(anchor)) {
                anchorBypass.delete(anchor);
                return;
            }
            if (!linkIsPrint(anchor)) {
                return;
            }
            e.preventDefault();
            e.stopImmediatePropagation();
            guard(function () {
                anchorBypass.add(anchor);
                try {
                    anchor.click();
                } finally {
                    anchorBypass.delete(anchor);
                }
            });
        },
        true
    );

    document.addEventListener(
        'submit',
        function (e) {
            var form = e.target;
            if (!form || form.tagName !== 'FORM') {
                return;
            }
            if (formBypass.has(form)) {
                return;
            }
            if (!formIsPrint(form)) {
                return;
            }
            e.preventDefault();
            e.stopImmediatePropagation();
            var submitter = e.submitter || null;
            guard(function () {
                formBypass.add(form);
                try {
                    if (typeof form.requestSubmit === 'function') {
                        if (submitter && submitter.form === form) {
                            form.requestSubmit(submitter);
                        } else {
                            form.requestSubmit();
                        }
                    } else {
                        nativeFormSubmit.call(form);
                    }
                } finally {
                    formBypass.delete(form);
                }
            });
        },
        true
    );

    HTMLFormElement.prototype.submit = function () {
        if (formBypass.has(this) || !formIsPrint(this)) {
            return nativeFormSubmit.call(this);
        }
        var form = this;
        guard(function () {
            formBypass.add(form);
            try {
                nativeFormSubmit.call(form);
            } finally {
                formBypass.delete(form);
            }
        });
    };

    if (typeof nativeWindowOpen === 'function') {
        window.open = function (url) {
            if (!windowOpenBypass && url && isPrintUrl(url, { kind: 'blank-link' })) {
                var args = arguments;
                guard(function () {
                    windowOpenBypass = true;
                    try {
                        nativeWindowOpen.apply(window, args);
                    } finally {
                        windowOpenBypass = false;
                    }
                });
                return null;
            }
            return nativeWindowOpen.apply(window, arguments);
        };
    }

    if (typeof nativeWindowPrint === 'function') {
        window.print = function () {
            if (printBypass) {
                return nativeWindowPrint.call(window);
            }
            guard(function () {
                printBypass = true;
                try {
                    nativeWindowPrint.call(window);
                } finally {
                    printBypass = false;
                }
            });
        };
    }

    window.PrinterCheck = {
        guard: guard,
        check: detectPrinters,
        isPrintUrl: isPrintUrl,
        open: openModal,
        close: cancelModal,
    };
})();
