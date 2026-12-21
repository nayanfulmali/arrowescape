# Arrow Escape: Tap Puzzle (Godot 4.3)

## APK বানানোর ধাপ (GitHub দিয়ে)

1. GitHub-এ নতুন repository খুলুন (যেমন `arrow-escape`)।
2. এই ফোল্ডারের **সব ফাইল** (লুকানো `.github` ফোল্ডারসহ) repository-তে আপলোড করুন।
3. আপলোড হলে `Actions` ট্যাবে "Build Android APK" নিজে থেকে চলবে (না চললে `Run workflow` চাপুন)।
4. ৫-১০ মিনিট পর সবুজ টিক এলে ওই run খুলুন, নিচে **Artifacts** থেকে `ArrowEscape-debug-apk` ডাউনলোড করুন।
5. zip খুলে APK ফোনে ইনস্টল করে টেস্ট করুন।

লাল ক্রস এলে run-এর লগ আমাকে পাঠান, আমি ঠিক করে দেব।

## পরে বদলাতে হবে

- `export_presets.cfg`-এ `package/unique_name` (এখন `com.nayanfulmali.arrowescape`) আপনার নিজের প্যাকেজ নামে বদলান।
- Play Store-এ নতুন অ্যাপের জন্য APK নয়, **AAB (release, নিজস্ব keystore দিয়ে সাইন)** লাগবে। সেটা পরের ধাপে।
