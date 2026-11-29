# libsignal: الكود الأصلي (Rust) بينادي دوال Java بأسمائها،
# فمنمنع R8 يشيلها أو يغيّر أسماءها.
-keep class org.signal.libsignal.** { *; }
-keep interface org.signal.libsignal.** { *; }
-keepclassmembers class * implements org.signal.libsignal.** { *; }
-keep class kotlin.Pair { *; }
