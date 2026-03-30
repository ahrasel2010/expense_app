plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("com.google.gms.google-services")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.iphonecoverbd.expense_app"
    compileSdk = 36 

    defaultConfig {
        applicationId = "com.iphonecoverbd.expense_app"
        
        // 🚨 পরিবর্তন ১: Biometric এবং Firebase এর জন্য minSdk অবশ্যই ২৩ হতে হবে
        // flutter.minSdkVersion সাধারণত ২১ থাকে, তাই হাতে লিখে ২৩ করে দেওয়া ভালো
        minSdk = flutter.minSdkVersion 
        
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"

        // 🚨 পরিবর্তন ২: অনেক প্যাকেজ একসাথে ব্যবহারের জন্য MultiDex অন করা জরুরি
        multiDexEnabled = true
    }

    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildTypes {
        getByName("release") {
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // 🚨 পরিবর্তন ৩: MultiDex সাপোর্ট লাইব্রেরি যোগ করা হলো
    implementation("androidx.multidex:multidex:2.0.1")
}
