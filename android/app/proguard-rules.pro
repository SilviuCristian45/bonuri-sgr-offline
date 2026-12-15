# Reguli R8 pentru google_mlkit_text_recognition:
# Aplicația folosește doar scriptul Latin (română/engleză), iar scripturile
# opționale (Chinese/Devanagari/Japanese/Korean) nu sunt incluse ca dependențe.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# R8 Full Mode (AGP 8+/9+) elimină constructorul implicit <init>() al claselor
# ComponentRegistrar instantiate prin reflecție de MlKitComponentDiscoveryService
# (CommonComponentRegistrar, VisionCommonRegistrar, TextRegistrar, BarcodeRegistrar).
-keep class * implements com.google.firebase.components.ComponentRegistrar {
    public <init>();
}
-keep class com.google.firebase.components.ComponentRegistrar { *; }

# Păstrează clasele și modulele ML Kit (OCR Latin + Barcode bundled)
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-keep class com.google.android.gms.dynamite.descriptors.com.google.mlkit.** { *; }
-keep class com.google.android.datatransport.cct.CctBackendFactory {
    public <init>();
}
