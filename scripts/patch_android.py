import pathlib
import sys

# --- AndroidManifest: permessi e ricevitori per le notifiche programmate
mp = pathlib.Path("android/app/src/main/AndroidManifest.xml")
m = mp.read_text()
if "ScheduledNotificationReceiver" not in m:
    if "<application" not in m or "</application>" not in m:
        sys.exit("AndroidManifest.xml: tag application non trovato")
    perms = (
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n'
        '    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n'
        '    <uses-permission android:name="android.permission.VIBRATE"/>\n'
        '    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" android:maxSdkVersion="32"/>\n'
        '    <uses-permission android:name="android.permission.USE_EXACT_ALARM"/>\n'
        "    "
    )
    receivers = (
        '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />\n'
        '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">\n'
        "            <intent-filter>\n"
        '                <action android:name="android.intent.action.BOOT_COMPLETED"/>\n'
        '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>\n'
        '                <action android:name="android.intent.action.QUICKBOOT_POWERON" />\n'
        '                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>\n'
        "            </intent-filter>\n"
        "        </receiver>\n"
        "    "
    )
    m = m.replace("<application", perms + "<application", 1)
    m = m.replace("</application>", receivers + "</application>", 1)
    mp.write_text(m)
    print("AndroidManifest: notifiche configurate")

# --- Pulsanti "Fatto"/"Rimanda" sulle notifiche e permesso batteria
m = mp.read_text()
if "ActionBroadcastReceiver" not in m:
    m = m.replace(
        "</application>",
        '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver" />\n    </application>',
        1,
    )
    m = m.replace(
        "<application",
        '<uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>\n    <application',
        1,
    )
    mp.write_text(m)
    print("AndroidManifest: azioni notifiche e batteria")

# --- Widget per la schermata Home e notifiche push (FCM)
m = mp.read_text()
if "UkeepWidget" not in m:
    extra = (
        '        <receiver android:name=".UkeepWidget" android:exported="true">\n'
        "            <intent-filter>\n"
        '                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />\n'
        "            </intent-filter>\n"
        '            <meta-data android:name="android.appwidget.provider" android:resource="@xml/ukeep_widget_info" />\n'
        "        </receiver>\n"
        '        <meta-data android:name="com.google.firebase.messaging.default_notification_icon" android:resource="@drawable/ic_stat" />\n'
        '        <meta-data android:name="com.google.firebase.messaging.default_notification_color" android:resource="@color/ukeep_accent" />\n'
        '        <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" android:value="ukeep_partner" />\n'
        "    "
    )
    m = m.replace("</application>", extra + "</application>", 1)
    mp.write_text(m)
    print("AndroidManifest: widget e push configurati")

# --- Widget "Ti penso" e tocchi sui widget (in background)
m = mp.read_text()
if "UkeepHugWidget" not in m:
    extra = (
        '        <receiver android:name=".UkeepHugWidget" android:exported="true">\n'
        "            <intent-filter>\n"
        '                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />\n'
        "            </intent-filter>\n"
        '            <meta-data android:name="android.appwidget.provider" android:resource="@xml/ukeep_hug_widget_info" />\n'
        "        </receiver>\n"
        '        <receiver android:name=".UkeepListWidget" android:exported="true">\n'
        "            <intent-filter>\n"
        '                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />\n'
        "            </intent-filter>\n"
        '            <meta-data android:name="android.appwidget.provider" android:resource="@xml/ukeep_list_widget_info" />\n'
        "        </receiver>\n"
        '        <receiver android:name="es.antonborri.home_widget.HomeWidgetBackgroundReceiver" android:exported="true">\n'
        "            <intent-filter>\n"
        '                <action android:name="es.antonborri.home_widget.action.BACKGROUND" />\n'
        "            </intent-filter>\n"
        "        </receiver>\n"
        '        <service android:name="es.antonborri.home_widget.HomeWidgetBackgroundService" '
        'android:permission="android.permission.BIND_JOB_SERVICE" android:exported="true" />\n'
        "    "
    )
    m = m.replace("</application>", extra + "</application>", 1)
    mp.write_text(m)
    print("AndroidManifest: widget Ti penso e tocchi configurati")

# --- Apertura link (download aggiornamenti) su Android 11+
m = mp.read_text()
if "android.intent.action.VIEW" not in m:
    q = (
        "    <queries>\n"
        "        <intent>\n"
        '            <action android:name="android.intent.action.VIEW" />\n'
        '            <data android:scheme="https" />\n'
        "        </intent>\n"
        "    </queries>\n"
    )
    m = m.replace("</manifest>", q + "</manifest>", 1)
    mp.write_text(m)
    print("AndroidManifest: apertura link configurata")

# --- Marcello: assistente vocale (schermata trasparente, ascolto, tendina)
m = mp.read_text()
if "MarcelloActivity" not in m:
    perms = "".join(
        f'<uses-permission android:name="android.permission.{p}"/>\n    '
        for p in ("RECORD_AUDIO", "SYSTEM_ALERT_WINDOW", "FOREGROUND_SERVICE",
                  "FOREGROUND_SERVICE_MICROPHONE", "INTERNET",
                  "USE_FULL_SCREEN_INTENT")
        if f'android.permission.{p}"' not in m
    ) + '<uses-feature android:name="android.hardware.microphone" android:required="false"/>\n    '
    m = m.replace("<application", perms + "<application", 1)
    extra = """        <activity
            android:name=".MarcelloActivity"
            android:exported="true"
            android:theme="@style/MarcelloTheme"
            android:launchMode="singleInstance"
            android:taskAffinity=""
            android:excludeFromRecents="true"
            android:label="Marcello"
            android:configChanges="orientation|screenSize|smallestScreenSize|screenLayout|uiMode|keyboardHidden">
            <intent-filter>
                <action android:name="android.intent.action.ASSIST" />
                <category android:name="android.intent.category.DEFAULT" />
            </intent-filter>
        </activity>
        <service
            android:name=".WakeService"
            android:exported="false"
            android:foregroundServiceType="microphone" />
        <service
            android:name=".MarcelloTile"
            android:exported="true"
            android:icon="@drawable/ic_stat"
            android:label="Marcello"
            android:permission="android.permission.BIND_QUICK_SETTINGS_TILE">
            <intent-filter>
                <action android:name="android.service.quicksettings.action.QS_TILE" />
            </intent-filter>
        </service>
    """
    m = m.replace("</application>", extra + "</application>", 1)
    q = """    <queries>
        <intent><action android:name="android.speech.RecognitionService" /></intent>
        <intent><action android:name="android.intent.action.TTS_SERVICE" /></intent>
    </queries>
"""
    m = m.replace("</manifest>", q + "</manifest>", 1)
    mp.write_text(m)
    print("AndroidManifest: Marcello configurato")

m = mp.read_text()
if "MarcelloWidget" not in m:
    extra = """        <receiver android:name=".MarcelloWidget" android:exported="true" android:label="Oi Marcello">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/marcello_widget_info" />
        </receiver>
    """
    m = m.replace("</application>", extra + "</application>", 1)
    mp.write_text(m)
    print("AndroidManifest: widget di Marcello configurato")

# R8 non deve toccare le classi usate dalla libreria nativa di Vosk
pp = pathlib.Path("android/app/proguard-rules.pro")
rules = pp.read_text() if pp.exists() else ""
if "org.vosk" not in rules:
    pp.write_text(rules + """
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.** { *; }
-keep class org.vosk.** { *; }
-dontwarn java.awt.**
""")

# --- local_auth (impronta) richiede FlutterFragmentActivity
for kt in pathlib.Path("android/app/src/main/kotlin").rglob("MainActivity.kt"):
    k = kt.read_text()
    if "FlutterFragmentActivity" not in k:
        k = k.replace("io.flutter.embedding.android.FlutterActivity",
                      "io.flutter.embedding.android.FlutterFragmentActivity")
        k = k.replace(": FlutterActivity()", ": FlutterFragmentActivity()")
        kt.write_text(k)
        print("MainActivity: FlutterFragmentActivity")

# --- Gradle: core library desugaring (richiesto da flutter_local_notifications)
gp = pathlib.Path("android/app/build.gradle.kts")
g = gp.read_text()
if "isCoreLibraryDesugaringEnabled" not in g:
    if "compileOptions {" in g:
        g = g.replace(
            "compileOptions {",
            "compileOptions {\n        isCoreLibraryDesugaringEnabled = true",
            1,
        )
    elif "\nandroid {" in g:
        g = g.replace(
            "\nandroid {",
            "\nandroid {\n    compileOptions {\n        isCoreLibraryDesugaringEnabled = true\n    }",
            1,
        )
    else:
        sys.exit("build.gradle.kts: blocco android non trovato")
if "coreLibraryDesugaring(" not in g:
    g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
if "vosk-android" not in g:
    g += (
        "\ndependencies {\n"
        '    implementation("com.alphacephei:vosk-android:0.3.75@aar")\n'
        '    implementation("net.java.dev.jna:jna:5.18.1@aar")\n'
        "}\n"
    )
gp.write_text(g)
print("build.gradle.kts: desugaring configurato")
