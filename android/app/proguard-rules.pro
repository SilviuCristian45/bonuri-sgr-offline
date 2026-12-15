# Reguli R8 pentru google_mlkit_text_recognition:
# Aplicația folosește doar scriptul Latin (română/engleză), iar scripturile
# opționale (Chinese/Devanagari/Japanese/Korean) nu sunt incluse ca dependențe.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
