# react-native-permissions Android setup

`react-native-permissions` requires you to declare which permissions the app will use
in `android/app/build.gradle` so it only bundles the relevant permission checks.

Add this block inside the `android { ... }` section of `android/app/build.gradle`:

```groovy
// react-native-permissions: only include permissions the app actually uses
def excludedPermissions = [
  // List permissions you do NOT use to keep the APK smaller (optional)
]
```

More importantly, open `node_modules/react-native-permissions/android/src/main/AndroidManifest.xml`
and confirm that the permissions listed there are compatible with your target SDK.

For this project, no extra Gradle changes are required beyond what autolinking provides.
The `AndroidManifest_additions.xml` file covers everything needed.
