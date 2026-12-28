# Video editor (pehla version)

## Backend
    cd backend
    python -m venv venv && source venv/bin/activate   # Windows: venv\Scripts\activate
    pip install -r requirements.txt
    python manage.py makemigrations core
    python manage.py migrate
    python manage.py runserver

## Android app
    cd mobile
    flutter create --platforms=android --org com.example .
    flutter pub get

1. `android_native/MainActivity.kt` ko
   `android/app/src/main/kotlin/com/example/video_editor_app/MainActivity.kt` par copy karein.
2. `android/app/build.gradle.kts` ke end mein add karein:

       dependencies {
           implementation("androidx.media3:media3-transformer:1.9.2")
           implementation("androidx.media3:media3-common:1.9.2")
       }

3. Android 9 ya us se purane phone ke liye AndroidManifest.xml mein:
   `<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29"/>`
4. `flutter run`

App abhi backend se connected nahi hai.
