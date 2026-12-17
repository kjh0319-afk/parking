"""Build-time native configuration, fail closed on unexpected Flutter templates."""
from pathlib import Path
import plistlib, shutil, re, json
ROOT=Path(__file__).resolve().parents[1]
def setup():
    android=ROOT/'android/app'
    manifest=android/'src/main/AndroidManifest.xml'
    text=manifest.read_text()
    perms='''
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <uses-feature android:name="android.hardware.camera" android:required="false" />
    <uses-feature android:name="android.hardware.sensor.barometer" android:required="false" />
    '''
    # Camera via image_picker's external camera intent needs no Android CAMERA permission.
    # Declaring it unnecessarily would require a separate runtime request.
    text=text.replace('<application',perms+'\n    <application',1)
    text=re.sub(r'android:label="[^"]+"','android:label="parking"',text)
    text=text.replace('<application','<application android:allowBackup="false"',1)
    manifest.write_text(text)
    activity=android/'src/main/kotlin/com/parking/parking/MainActivity.kt'
    activity.parent.mkdir(parents=True,exist_ok=True)
    shutil.copy(ROOT/'native/MainActivity.kt',activity)
    gradle=android/'build.gradle.kts'
    text=gradle.read_text()
    text=re.sub(r'minSdk = .*', 'minSdk = 24', text)
    # No WorkManager dependency. Explicit release keep configuration nonetheless.
    marker=next((m for m in ['getByName("release") {', 'release {'] if m in text), None)
    if marker is None: raise RuntimeError('Unexpected Android release template')
    text=text.replace(marker,marker+'\n            isMinifyEnabled = false\n            isShrinkResources = false\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',1)
    # Flutter template release defaults to debug signing; optional stable private key.
    text=text.replace('buildTypes {','''signingConfigs {
        create("parkingRelease") {
            val keyFile = System.getenv("PARKING_KEYSTORE")
            if (!keyFile.isNullOrBlank()) {
                storeFile = file(keyFile)
                storePassword = System.getenv("KEYSTORE_PASSWORD")
                keyAlias = System.getenv("KEY_ALIAS")
                keyPassword = System.getenv("KEY_PASSWORD")
            }
        }
    }
    buildTypes {''',1)
    text=text.replace('signingConfig = signingConfigs.getByName("debug")','signingConfig = if (System.getenv("PARKING_KEYSTORE").isNullOrBlank()) signingConfigs.getByName("debug") else signingConfigs.getByName("parkingRelease")')
    gradle.write_text(text)
    (android/'proguard-rules.pro').write_text('-keep class io.flutter.** { *; }\n-keep class com.parking.parking.** { *; }\n')
    drawable=android/'src/main/res/drawable'
    drawable.mkdir(parents=True,exist_ok=True)
    (drawable/'ic_parking_notification.xml').write_text('''<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24"><path android:fillColor="#FFFFFFFF" android:pathData="M6,3h7a6,6 0,0 1,0 12H10v6H6zM10,7v4h3a2,2 0,0 0,0 -4z"/></vector>''')
    plist=ROOT/'ios/Runner/Info.plist'
    with plist.open('rb') as f: data=plistlib.load(f)
    data.update({'CFBundleDisplayName':'parking','CFBundleName':'parking',
      'NSLocationWhenInUseUsageDescription':'주차한 차량의 GPS 위치를 저장하기 위해 위치를 사용합니다.',
      'NSCameraUsageDescription':'주차 구역과 기둥 번호를 사진으로 기록하기 위해 카메라를 사용합니다.',
      'NSPhotoLibraryUsageDescription':'주차 사진을 처리하기 위해 사진 접근이 필요할 수 있습니다.',
      'NSMotionUsageDescription':'주차 위치의 기압을 측정하기 위해 기압계 센서를 사용합니다.'})
    with plist.open('wb') as f: plistlib.dump(data,f)
    # Keep generated AppDelegate compatible with the selected stable Flutter template.
    app=ROOT/'ios/Runner/AppDelegate.swift'
    text=app.read_text()
    bridge=(ROOT/'native/DeviceBridge.swift').read_text()
    # Append to the same compilation unit, avoiding Xcode project source membership edits.
    text=text.replace('import Flutter','import Flutter\nimport UserNotifications',1)
    declaration='@objc class AppDelegate: FlutterAppDelegate'
    if declaration not in text: raise RuntimeError('Unexpected AppDelegate declaration')
    text=re.sub(r'(@objc class AppDelegate[^\{]+\{)', r'\1\n  private let parkingBridge = DeviceBridge()', text, count=1)
    registration='GeneratedPluginRegistrant.register(with: self)'
    implicit='GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)'
    if implicit in text:
        text=text.replace(implicit,implicit+'\n    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ParkingDeviceBridge") { parkingBridge.register(registrar.messenger()) }')
    elif registration in text:
        text=text.replace(registration,registration+'\n    if let registrar = self.registrar(forPlugin: "ParkingDeviceBridge") { parkingBridge.register(registrar.messenger()) }')
    else: raise RuntimeError('Plugin registration hook not found')
    # Display notifications when app is in foreground as well.
    pos=text.index(declaration)
    insert=text.index('{',pos)+1
    text=text[:insert]+'''
  override func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .sound])
  }
'''+text[insert:]
    text=text.replace('return super.application(application, didFinishLaunchingWithOptions: launchOptions)','UNUserNotificationCenter.current().delegate = self\n    return super.application(application, didFinishLaunchingWithOptions: launchOptions)')
    text+='\n'+bridge
    app.write_text(text)
    pbx=ROOT/'ios/Runner.xcodeproj/project.pbxproj'
    text=pbx.read_text();text=re.sub(r'IPHONEOS_DEPLOYMENT_TARGET = [^;]+;', 'IPHONEOS_DEPLOYMENT_TARGET = 13.0;', text)
    text=re.sub(r'PRODUCT_BUNDLE_IDENTIFIER = [^;]+;', 'PRODUCT_BUNDLE_IDENTIFIER = com.parking.parking;', text)
    pbx.write_text(text)
    pod=ROOT/'ios/Podfile'
    if pod.exists():
        text=pod.read_text()
        text=re.sub(r"#?\s*platform :ios, '[^']+'", "platform :ios, '13.0'", text)
        pod.write_text(text)
    generate_icons()

def generate_icons():
    from PIL import Image,ImageDraw,ImageFont
    # P comes from the build runner's DejaVu/Liberation font.
    font=next((Path(p) for p in ['/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf','/System/Library/Fonts/Supplemental/Arial Bold.ttf'] if Path(p).exists()),None)
    if font is None: raise RuntimeError('Icon font unavailable')
    im=Image.new('RGB',(1024,1024),'#3557A0'); d=ImageDraw.Draw(im)
    d.rounded_rectangle((54,54,970,970),radius=150,outline='white',width=24)
    f=ImageFont.truetype(str(font),660)
    box=d.textbbox((0,0),'P',font=f)
    d.text(((1024-(box[2]-box[0]))/2-box[0],(1024-(box[3]-box[1]))/2-box[1]),'P',font=f,fill='white')
    (ROOT/'assets').mkdir(exist_ok=True);im.save(ROOT/'assets/icon.png')
    for dpi,size in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
        target=ROOT/f'android/app/src/main/res/mipmap-{dpi}/ic_launcher.png'
        target.parent.mkdir(parents=True,exist_ok=True);im.resize((size,size)).save(target)
    icons=ROOT/'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    info=json.loads((icons/'Contents.json').read_text())
    for entry in info['images']:
        if 'filename' in entry:
            points=float(entry['size'].split('x')[0]);scale=float(entry['scale'].rstrip('x'))
            size=round(points*scale);im.resize((size,size)).save(icons/entry['filename'])
    # Store-ready icon remains opaque, with no transparency.

if __name__=='__main__': setup()
