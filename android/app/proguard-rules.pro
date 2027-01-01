# Vosk, yerel koda JNA üzerinden yansımayla ulaşır.
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.** { *; }
-keep class org.vosk.** { *; }
-dontwarn java.awt.**
# LiteRT-LM yerel koddan Kotlin sınıflarına adlarıyla ulaşır.
-keep class com.google.ai.edge.litertlm.** { *; }
