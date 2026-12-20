#!/usr/bin/env bash
# Compila IOS18Anim.apk (modulo LSPosed, solo animacion de notificacion emergente "Detallado").
set -euo pipefail
cd "$(dirname "$0")"
W=build_anim
rm -rf "$W"
mkdir -p "$W/src/com/bayron/ios18anim" "$W/stubs/de/robv/android/xposed/callbacks" \
         "$W/res/values" "$W/assets" "$W/classes" "$W/stubcls" "$W/compiled" "$W/dex"

# ---------- Stubs de la API de Xposed (solo para compilar; en el telefono se usa la real) ----------
cat > "$W/stubs/de/robv/android/xposed/IXposedHookLoadPackage.java" <<'EOF'
package de.robv.android.xposed;
import de.robv.android.xposed.callbacks.XC_LoadPackage;
public interface IXposedHookLoadPackage {
    void handleLoadPackage(XC_LoadPackage.LoadPackageParam lpparam) throws Throwable;
}
EOF
cat > "$W/stubs/de/robv/android/xposed/callbacks/XC_LoadPackage.java" <<'EOF'
package de.robv.android.xposed.callbacks;
public class XC_LoadPackage {
    public static class LoadPackageParam {
        public String packageName;
        public ClassLoader classLoader;
    }
}
EOF
cat > "$W/stubs/de/robv/android/xposed/XC_MethodHook.java" <<'EOF'
package de.robv.android.xposed;
public abstract class XC_MethodHook {
    public XC_MethodHook() {}
    protected void beforeHookedMethod(MethodHookParam param) throws Throwable {}
    protected void afterHookedMethod(MethodHookParam param) throws Throwable {}
    public static class MethodHookParam {
        public Object thisObject;
        public Object[] args;
    }
}
EOF
cat > "$W/stubs/de/robv/android/xposed/XposedBridge.java" <<'EOF'
package de.robv.android.xposed;
public final class XposedBridge {
    public static void log(String text) {}
    public static java.util.Set<Object> hookAllMethods(Class<?> c, String name, XC_MethodHook cb) { return null; }
}
EOF
cat > "$W/stubs/de/robv/android/xposed/XposedHelpers.java" <<'EOF'
package de.robv.android.xposed;
public final class XposedHelpers {
    public static Class<?> findClass(String name, ClassLoader cl) { return null; }
}
EOF

# ---------- Codigo del modulo ----------
cat > "$W/src/com/bayron/ios18anim/Main.java" <<'EOF'
package com.bayron.ios18anim;

import android.animation.TimeInterpolator;
import android.animation.ValueAnimator;
import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.XposedHelpers;
import de.robv.android.xposed.callbacks.XC_LoadPackage.LoadPackageParam;

/**
 * Animacion de caida de la notificacion emergente (estilo Detallado) con resorte tipo iOS.
 * Ajusta DURATION_MS, DECAY y OMEGA para cambiar la duracion y el rebote.
 */
public class Main implements IXposedHookLoadPackage {
    private static final String ROW =
            "com.android.systemui.statusbar.notification.row.ExpandableNotificationRow";

    /** Duracion total de la caida, en milisegundos. */
    private static final long DURATION_MS = 450L;
    /** Amortiguacion: mas alto = menos rebote. */
    private static final double DECAY = 5.5;
    /** Frecuencia del resorte: mas alto = rebote mas rapido. */
    private static final double OMEGA = 7.0;

    private static final ThreadLocal<Boolean> IN_APPEAR = new ThreadLocal<Boolean>();

    private static final TimeInterpolator SPRING = new TimeInterpolator() {
        @Override
        public float getInterpolation(float t) {
            if (t <= 0f) return 0f;
            if (t >= 1f) return 1f;
            double v = 1.0 - Math.exp(-DECAY * t)
                    * (Math.cos(OMEGA * t) + (DECAY / OMEGA) * Math.sin(OMEGA * t));
            return (float) v;
        }
    };

    @Override
    public void handleLoadPackage(LoadPackageParam lpp) throws Throwable {
        if (!"com.android.systemui".equals(lpp.packageName)) return;
        try {
            Class<?> row = XposedHelpers.findClass(ROW, lpp.classLoader);

            // performAddAnimation(delay, duration, isHeadsUpAppear, isHeadsUpCycling, onEnd)
            XposedBridge.hookAllMethods(row, "performAddAnimation", new XC_MethodHook() {
                @Override
                protected void beforeHookedMethod(MethodHookParam p) {
                    Object[] a = p.args;
                    if (a != null && a.length >= 5 && Boolean.TRUE.equals(a[2])) {
                        a[1] = Long.valueOf(DURATION_MS);
                        IN_APPEAR.set(Boolean.TRUE);
                        XposedBridge.log("IOS18Anim: caida de notificacion emergente -> "
                                + DURATION_MS + " ms");
                    }
                }

                @Override
                protected void afterHookedMethod(MethodHookParam p) {
                    IN_APPEAR.remove();
                }
            });

            // Los animadores que se inician durante esa llamada usan el resorte.
            XposedBridge.hookAllMethods(ValueAnimator.class, "start", new XC_MethodHook() {
                @Override
                protected void beforeHookedMethod(MethodHookParam p) {
                    if (Boolean.TRUE.equals(IN_APPEAR.get())) {
                        ValueAnimator va = (ValueAnimator) p.thisObject;
                        va.setInterpolator(SPRING);
                        va.setDuration(DURATION_MS);
                    }
                }
            });

            XposedBridge.log("IOS18Anim: hooks instalados");
        } catch (Throwable t) {
            XposedBridge.log("IOS18Anim: fallo al instalar hooks: " + t);
        }
    }
}
EOF

# ---------- Manifest y recursos ----------
cat > "$W/AndroidManifest.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.bayron.ios18anim"
    android:versionCode="1"
    android:versionName="1.0">
    <application android:label="IOS18 Anim">
        <meta-data android:name="xposedmodule" android:value="true" />
        <meta-data android:name="xposeddescription"
            android:value="Animacion de la notificacion emergente (Detallado) estilo iOS 18" />
        <meta-data android:name="xposedminversion" android:value="82" />
        <meta-data android:name="xposedscope" android:resource="@array/xposed_scope" />
    </application>
</manifest>
EOF
cat > "$W/res/values/arrays.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string-array name="xposed_scope">
        <item>com.android.systemui</item>
    </string-array>
</resources>
EOF
echo "com.bayron.ios18anim.Main" > "$W/assets/xposed_init"

# ---------- Solo comprobar sintaxis (sin Android SDK) ----------
if [ -n "${CHECK_ONLY:-}" ]; then
  mkdir -p "$W/astubs/android/animation"
  cat > "$W/astubs/android/animation/TimeInterpolator.java" <<'EOF'
package android.animation;
public interface TimeInterpolator { float getInterpolation(float input); }
EOF
  cat > "$W/astubs/android/animation/ValueAnimator.java" <<'EOF'
package android.animation;
public class ValueAnimator {
    public void setInterpolator(TimeInterpolator i) {}
    public ValueAnimator setDuration(long d) { return this; }
    public void start() {}
}
EOF
  javac --release 11 -d "$W/stubcls" $(find "$W/stubs" "$W/astubs" -name '*.java')
  javac --release 11 -cp "$W/stubcls" -d "$W/classes" "$W/src/com/bayron/ios18anim/Main.java"
  echo "Sintaxis OK"
  exit 0
fi

# ---------- Compilacion real ----------
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)
JAR=$(ls -d "$SDK"/platforms/android-* | sort -V | tail -1)/android.jar

javac --release 11 -d "$W/stubcls" $(find "$W/stubs" -name '*.java')
javac --release 11 -cp "$JAR:$W/stubcls" -d "$W/classes" "$W/src/com/bayron/ios18anim/Main.java"
"$BT/d8" --release --min-api 34 --lib "$JAR" --output "$W/dex" \
  $(find "$W/classes" -name '*.class' -path '*com/bayron/*')

"$BT/aapt2" compile --dir "$W/res" -o "$W/compiled"
"$BT/aapt2" link -o "$W/unsigned.apk" -I "$JAR" --manifest "$W/AndroidManifest.xml" \
  --min-sdk-version 34 --target-sdk-version 36 -A "$W/assets" "$W"/compiled/*.flat
zip -qj "$W/unsigned.apk" "$W/dex/classes.dex"
"$BT/zipalign" -f 4 "$W/unsigned.apk" "$W/aligned.apk"
keytool -genkeypair -keystore "$W/k.jks" -storepass android -keypass android -alias k \
  -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=ios18anim" >/dev/null 2>&1
"$BT/apksigner" sign --ks "$W/k.jks" --ks-pass pass:android --key-pass pass:android \
  --out IOS18Anim.apk "$W/aligned.apk"
echo "Listo: IOS18Anim.apk"
