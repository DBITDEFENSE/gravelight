#!/bin/bash
# Temporary: answers design questions on an Apple silicon Mac. Removed once they are settled.
W="$RUNNER_TEMP/probe é"; OUT="$RUNNER_TEMP/probe_out"; mkdir -p "$W" "$OUT"
L="$GITHUB_WORKSPACE/launcher"
say() { echo; echo "##### $*"; }
say system; sw_vers; uname -m; sysctl -n machdep.cpu.brand_string; id -un; system_profiler SPDisplaysDataType 2>/dev/null | head -20
say engines; cd "$W"
cat > get.js <<'JS'
const zr = require(process.argv[2] + '/src/zip_range.js');
zr.extractEntry('https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz', 'templates/macos.zip', 'macos.zip',
  { sha256: '88df5e2e6fee99088699be66e6d42e4da4fb0c5619d054297d755a49558a4792' }).then(() => console.log('template archive fetched'), (e) => { console.error(e); process.exit(1); });
JS
node get.js "$L"; unzip -o -q -j macos.zip 'macos_template.app/Contents/MacOS/godot_macos_release.universal'
curl -sSL -o godot.zip https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_macos.universal.zip; ditto -xk godot.zip .; du -sm Godot.app
codesign --verify --verbose=2 godot_macos_release.universal; echo "official signature of the bare release build: exit $?"
ED="$W/Godot.app/Contents/MacOS/Godot"
curl -sSL -o webrtc.zip https://github.com/godotengine/webrtc-native/releases/download/1.2.2-stable/godot-extension-webrtc_native.zip
say project; G="$W/My Game"; mkdir -p "$G/addons/webrtc"; unzip -q webrtc.zip -d "$W/webrtc_x"; cp -R "$(dirname "$(find "$W/webrtc_x" -type d -name 'libwebrtc_native.macos.template_release.universal.framework' | head -1)")" "$G/addons/webrtc/lib"
find "$G/addons/webrtc/lib" -name '*.dylib' -exec shasum -a 256 {} \; ; find "$G/addons/webrtc/lib" -maxdepth 1 | head -20
(cd "$GITHUB_WORKSPACE" && git show HEAD:addons/webrtc/webrtc.gdextension) > "$G/addons/webrtc/webrtc.gdextension"; head -5 "$G/addons/webrtc/webrtc.gdextension"
cd "$G"
cat > project.godot <<'P'
config_version=5
[application]
config/name="CZ PROBE"
run/main_scene="res://main.tscn"
config/use_custom_user_dir=true
config/custom_user_dir_name="Godot/app_userdata/CZ PROBE WIN"
config/custom_user_dir_name.macos="Godot/app_userdata/CZ PROBE MAC"
[rendering]
renderer/rendering_method="forward_plus"
textures/vram_compression/import_etc2_astc=true
P
cat > main.tscn <<'P'
[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://main.gd" id="1"]
[node name="Main" type="Node3D"]
script = ExtResource("1")
P
cat > main.gd <<'P'
extends Node3D
var t := 0.0
var n := 0
func _ready() -> void:
	print("PROBE exe=", OS.get_executable_path())
	print("PROBE res=", ProjectSettings.globalize_path("res://"), " user=", OS.get_user_data_dir())
	print("PROBE arch=", Engine.get_architecture_name(), " template=", OS.has_feature("template"), " s3tc=", OS.has_feature("s3tc"), " etc2=", OS.has_feature("etc2"), " astc=", OS.has_feature("astc"), " user args=", OS.get_cmdline_user_args())
	print("PROBE driver=", RenderingServer.get_current_rendering_driver_name(), " method=", RenderingServer.get_current_rendering_method(), " gpu=", RenderingServer.get_video_adapter_name(), " type=", RenderingServer.get_video_adapter_type(), " display=", DisplayServer.get_name(), " scale=", DisplayServer.screen_get_scale())
	var pc = WebRTCPeerConnection.new()
	print("PROBE webrtc class=", ClassDB.class_exists("WebRTCLibPeerConnection"), " init=", pc.initialize({}), " channel=", pc.create_data_channel("a", {"negotiated": true, "id": 1}), " offer=", pc.create_offer())
	var tex = load("res://tex.png"); print("PROBE texture ", tex, " ", tex.get_size() if tex else "")
	var cam := Camera3D.new(); cam.position = Vector3(0, 0, 4); add_child(cam)
	var box := MeshInstance3D.new(); box.mesh = BoxMesh.new(); add_child(box)
	var m := StandardMaterial3D.new(); m.albedo_texture = tex; box.material_override = m
	var sun := DirectionalLight3D.new(); sun.rotation = Vector3(-0.7, 0.5, 0); sun.shadow_enabled = true; add_child(sun)
func _process(d: float) -> void:
	t += d; n += 1
	if t > 5.0: print("PROBE fps=", n / t); t = -1e9
P
python3 - <<'P'
import struct, zlib
w=h=64
raw=b''.join(b'\0'+bytes(v for x in range(w) for v in (x*4,y*4,128)) for y in range(h))
def c(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d))
open('tex.png','wb').write(b'\x89PNG\r\n\x1a\n'+c(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+c(b'IDAT',zlib.compress(raw))+c(b'IEND',b''))
P
cd /; time "$ED" --headless --audio-driver Dummy --path "$G" --import > "$OUT/import.log" 2>&1; echo "import exit $?"; grep -a "ERROR" "$OUT/import.log" | head
sed -i '' 's#compress/mode=0#compress/mode=2#' "$G/tex.png.import"; "$ED" --headless --audio-driver Dummy --path "$G" --import >/dev/null 2>&1; echo "etc2 only:"; grep "path\|formats" "$G/tex.png.import"; cp "$G/tex.png.import" "$W/one.import"
echo 'textures/vram_compression/import_s3tc_bptc=true' >> "$G/project.godot"; "$ED" --headless --audio-driver Dummy --path "$G" --import >/dev/null 2>&1; echo "with import_s3tc_bptc:"; grep "path\|formats" "$G/tex.png.import"
say "A: app wrapper, Resources is a link to the game folder"
A="$G/CLAUDE ZOMBIES.app"; mkdir -p "$A/Contents/MacOS"; cp -c "$W/godot_macos_release.universal" "$A/Contents/MacOS/CLAUDE ZOMBIES"; ln -s ../.. "$A/Contents/Resources"; cp "$L/build/icon.icns" "$G/ClaudeZombies.icns"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>CLAUDE ZOMBIES</string>
<key>CFBundleIdentifier</key><string>dev.gravelight.claudezombies</string>
<key>CFBundleName</key><string>CLAUDE ZOMBIES</string><key>CFBundleDisplayName</key><string>CLAUDE ZOMBIES</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleShortVersionString</key><string>4.7.2</string><key>CFBundleVersion</key><string>4.7.2</string>
<key>CFBundleIconFile</key><string>ClaudeZombies.icns</string>
<key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>
<key>LSMinimumSystemVersion</key><string>11.0</string><key>NSHighResolutionCapable</key><true/>
<key>LSSupportsGameMode</key><true/><key>GCSupportsGameMode</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Voice chat.</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
P
touch "$A/Contents/.gdignore"
BIN="$A/Contents/MacOS/CLAUDE ZOMBIES"
"$BIN" --headless --audio-driver Dummy --quit-after 20 --log-file "$OUT/app.log" -- --hello 2>&1 | head -20; echo "exit ${PIPESTATUS[0]}"
echo "editor build:"; "$ED" --headless --audio-driver Dummy --path "$G" --quit-after 20 res://main.tscn 2>&1 | grep PROBE
say windows
cat > "$W/win.js" <<'J'
ObjC.import('CoreGraphics'); ObjC.import('AppKit');
function run(argv) {
  const pid = Number(argv[0]);
  const mine = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0))).filter((w) => w.kCGWindowOwnerPID === pid);
  const a = $.NSRunningApplication.runningApplicationWithProcessIdentifier(pid);
  const app = a.isNil() ? null : { name: ObjC.unwrap(a.localizedName), id: ObjC.unwrap(a.bundleIdentifier), url: a.bundleURL.isNil() ? null : ObjC.unwrap(a.bundleURL.path), active: a.active, policy: a.activationPolicy };
  return JSON.stringify({ windows: mine.map((w) => [w.kCGWindowOwnerName, w.kCGWindowLayer, w.kCGWindowBounds]), app, front: ObjC.unwrap($.NSWorkspace.sharedWorkspace.frontmostApplication.localizedName) });
}
J
q() { osascript -l JavaScript "$W/win.js" $1; }
try() { # name, exe, args
  local name="$1"; shift
  say "window: $name"; "$@" --audio-driver Dummy --log-file "$OUT/$name.log" > "$OUT/$name.out" 2>&1 & local pid=$!
  for i in 1 2 3 4 5 6 7 8 9; do sleep 1; q $pid; done
  screencapture -x "$OUT/$name.png"
  LC_ALL=en_US.UTF-8 ps -axww -o pid=,comm= | grep -E "CLAUDE ZOMBIES|Contents/MacOS/Godot" | grep -v grep; lsappinfo info -only name,bundleid,bundlepath,LSApplicationCategoryType $pid 2>&1 | head
  open -a TextEdit; sleep 2; echo "after TextEdit: $(q $pid | sed 's/.*front/front/')"
  osascript -l JavaScript -e "ObjC.import('AppKit'); \$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid).activateWithOptions(3)"; sleep 1; echo "after activateWithOptions: $(q $pid | sed 's/.*front/front/')"
  open -a TextEdit; sleep 2; [ -n "$APPB" ] && { open "$APPB"; sleep 2; echo "after open bundle: $(q $pid | sed 's/.*front/front/')"; pgrep -fl "MacOS/CLAUDE"; }
  kill $pid; for i in 1 2 3 4 5 6 7 8 9 10; do sleep 0.3; kill -0 $pid 2>/dev/null || break; done; kill -0 $pid 2>/dev/null && { echo "still there 3 s after SIGTERM"; kill -9 $pid; }; wait $pid; echo "exit $?"; pkill -x TextEdit
  grep -a "PROBE\|ERROR\|WARN\|Metal\|Vulkan\|OpenGL\|error" "$OUT/$name.out" | head -30
}
APPB="$A" try app_default "$BIN"
APPB="" try editor_default "$ED" --path "$G"
APPB="" try app_vulkan "$BIN" --rendering-driver vulkan
APPB="" try app_opengl "$BIN" --rendering-driver opengl3
APPB="$A" try app_fullscreen "$BIN" --fullscreen
say "arch from a translated parent"; arch -x86_64 /usr/bin/true && { arch -x86_64 /bin/bash -c "'$BIN' --headless --quit-after 3" 2>&1 | grep "PROBE arch"; arch -x86_64 /bin/bash -c "/usr/bin/arch -arm64 '$BIN' --headless --quit-after 3" 2>&1 | grep "PROBE arch"; }
say "portable git, with the bare environment an app from the Finder has"
R="$W/git"; mkdir -p "$R"; curl -sSL https://github.com/desktop/dugite-native/releases/download/v2.56.1-1/dugite-native-v2.56.1-43cd244-macOS-$([ "$(uname -m)" = arm64 ] && echo arm64 || echo x64).tar.gz | /usr/bin/tar -xz -C "$R"
E=(env -i HOME="$W/home" PATH="$R/bin:/usr/bin:/bin:/usr/sbin:/sbin" GIT_EXEC_PATH="$R/libexec/git-core" GIT_TEMPLATE_DIR="$R/share/git-core/templates" GIT_CONFIG_SYSTEM="$R/etc/gitconfig" GIT_TERMINAL_PROMPT=0); mkdir -p "$W/home"
"${E[@]}" "$R/bin/git" --version; "${E[@]}" "$R/bin/git" lfs version; "${E[@]}" "$R/bin/git" ls-remote --heads https://github.com/DBITDEFENSE/gravelight.git master; echo "exit $?"
codesign -dv "$R/bin/git" 2>&1 | head -4; codesign -dv "$R/libexec/git-core/git-lfs" 2>&1 | grep -i "sign\|auth\|flags"; env -i /usr/bin/xcode-select -p
ls -la "$OUT"
