# The text-recognition plugin can also use the Chinese, Devanagari, Japanese
# and Korean readers; only the Latin one is included (credit scores are
# digits), so the release shrinker shouldn't look for the others.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
