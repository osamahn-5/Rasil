# libsignal: الكود الأصلي (Rust) بينادي دوال Java بأسمائها،
# فمنمنع R8 يشيلها أو يغيّر أسماءها.
-keep class org.signal.libsignal.** { *; }
-keep interface org.signal.libsignal.** { *; }
-keepclassmembers class * implements org.signal.libsignal.** { *; }
-keep class kotlin.Pair { *; }

# SQLCipher: الكود الأصلي بينادي دوال Java بأسمائها كمان
-keep,includedescriptorclasses class net.zetetic.database.** { *; }
-keep,includedescriptorclasses interface net.zetetic.database.** { *; }
-dontwarn net.zetetic.database.**

# مخزن Signal على الخزنة (١.٦ب): libsignal بينادي دواله بأسمائها
-keep class app.rasil.VaultStore { *; }
