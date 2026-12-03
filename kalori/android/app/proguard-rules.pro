# Keep TensorFlow Lite native & Java classes during R8 minification
-keep class org.tensorflow.lite.** { *; }
-dontwarn org.tensorflow.lite.**
