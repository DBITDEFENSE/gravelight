#!/bin/bash
# Temporary: answers design questions on a real Mac. Removed once they are settled.
W="$RUNNER_TEMP/probe dir"; OUT="$RUNNER_TEMP/probe_out"; mkdir -p "$W" "$OUT"
L="$GITHUB_WORKSPACE/launcher"
say() { echo; echo "##### $*"; }
say system; sw_vers; uname -m; sysctl -n machdep.cpu.brand_string; csrutil status; spctl --status; id -un; echo "PATH=$PATH"
say tools; xcode-select -p; file /usr/bin/codesign_allocate /usr/bin/git /usr/bin/codesign /usr/bin/xattr; which -a git git-lfs; arch -x86_64 /usr/bin/true && echo "rosetta ok"
say engines; cd "$W"
cat > get.js <<'JS'
const zr = require(process.argv[2] + '/src/zip_range.js');
(async () => {
  await zr.extractEntry('https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz', 'templates/macos.zip', 'macos.zip',
    { sha256: '88df5e2e6fee99088699be66e6d42e4da4fb0c5619d054297d755a49558a4792' });
  console.log('template archive fetched');
})().catch((e) => { console.error(e); process.exit(1); });
JS
time node get.js "$L"; unzip -o -q -j macos.zip 'macos_template.app/Contents/MacOS/godot_macos_release.universal'; ls -la; xattr -l godot_macos_release.universal; codesign -dv --verbose=2 godot_macos_release.universal 2>&1
curl -sSL -o godot.zip https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_macos.universal.zip; ditto -xk godot.zip .; xattr -l Godot.app; codesign -dv --verbose=2 Godot.app 2>&1; codesign -d --entitlements - Godot.app 2>/dev/null | head -40
ED="$W/Godot.app/Contents/MacOS/Godot"
say project; G="$W/My Game"; mkdir -p "$G"; cd "$G"
cat > project.godot <<'P'
config_version=5
[application]
config/name="CZ PROBE"
run/main_scene="res://main.tscn"
[rendering]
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
func _ready() -> void:
	print("PROBE exe=", OS.get_executable_path())
	print("PROBE res=", ProjectSettings.globalize_path("res://"), " user=", OS.get_user_data_dir())
	print("PROBE arch=", Engine.get_architecture_name(), " template=", OS.has_feature("template"), " release=", OS.has_feature("release"), " editor=", OS.has_feature("editor"))
	print("PROBE s3tc=", OS.has_feature("s3tc"), " etc2=", OS.has_feature("etc2"), " astc=", OS.has_feature("astc"), " args=", OS.get_cmdline_args(), " user args=", OS.get_cmdline_user_args())
	print("PROBE driver=", RenderingServer.get_current_rendering_driver_name(), " method=", RenderingServer.get_current_rendering_method(), " gpu=", RenderingServer.get_video_adapter_name(), " display=", DisplayServer.get_name(), " scale=", DisplayServer.screen_get_scale())
	var cam := Camera3D.new(); cam.position = Vector3(0, 0, 4); add_child(cam)
	var box := MeshInstance3D.new(); box.mesh = BoxMesh.new(); add_child(box)
	var sun := DirectionalLight3D.new(); sun.rotation = Vector3(-0.7, 0.5, 0); add_child(sun)
P
python3 - <<'P'
import struct, zlib
w=h=64
raw=b''.join(b'\0'+bytes(v for x in range(w) for v in (x*4,y*4,128)) for y in range(h))
def c(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d))
open('tex.png','wb').write(b'\x89PNG\r\n\x1a\n'+c(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+c(b'IDAT',zlib.compress(raw))+c(b'IEND',b''))
P
cd /; time "$ED" --headless --audio-driver Dummy --path "$G" --import 2>&1 | tail -4
sed -i '' 's#compress/mode=0#compress/mode=2#' "$G/tex.png.import"; "$ED" --headless --audio-driver Dummy --path "$G" --import 2>&1 | tail -2; cat "$G/tex.png.import" | head -20; ls "$G/.godot/imported"
say "B: bare binary beside project.godot, started from /"
cp "$W/godot_macos_release.universal" "$G/ClaudeZombies"; cd /
"$G/ClaudeZombies" --version; echo "version exit $?"
"$G/ClaudeZombies" --headless --audio-driver Dummy --quit-after 20 --log-file "$OUT/bare.log" -- --hello 2>&1 | head -20; echo "exit ${PIPESTATUS[0]}"
say "A: app wrapper, Resources is a link to the game folder"
A="$G/CLAUDE ZOMBIES.app"; mkdir -p "$A/Contents/MacOS"; cp "$W/godot_macos_release.universal" "$A/Contents/MacOS/ClaudeZombies"; ln -s ../.. "$A/Contents/Resources"; cp "$L/build/icon.icns" "$G/ClaudeZombies.icns"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ClaudeZombies</string>
<key>CFBundleIdentifier</key><string>dev.gravelight.claudezombies</string>
<key>CFBundleName</key><string>CLAUDE ZOMBIES</string><key>CFBundleDisplayName</key><string>CLAUDE ZOMBIES</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleShortVersionString</key><string>4.7.2</string><key>CFBundleVersion</key><string>4.7.2</string>
<key>CFBundleIconFile</key><string>ClaudeZombies.icns</string>
<key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>
<key>LSMinimumSystemVersion</key><string>11.0</string><key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Voice chat.</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
P
touch "$A/Contents/.gdignore"
"$A/Contents/MacOS/ClaudeZombies" --headless --audio-driver Dummy --quit-after 20 --log-file "$OUT/app.log" -- --hello 2>&1 | head -20; echo "exit ${PIPESTATUS[0]}"
say "the editor's scan of a project with the wrapper in it"; "$ED" --headless --audio-driver Dummy --path "$G" --import 2>&1 | tail -4; "$ED" --headless --audio-driver Dummy --path "$G" --quit-after 5 res://main.tscn 2>&1 | grep PROBE
say "codesign: does it need codesign_allocate?"
cp "$W/godot_macos_release.universal" "$W/s1"; CODESIGN_ALLOCATE=/usr/bin/false codesign --force --sign - "$W/s1"; echo "with a broken helper: exit $?"; codesign -dv "$W/s1" 2>&1 | head -8
strings -a /usr/bin/codesign | grep -i allocate | head; log show --last 1m --predicate 'process == "codesign"' 2>/dev/null | tail -5
say "codesign the wrapper with the link in place, then before the link"
cp -R "$A" "$W/copy.app"; codesign --force --sign - "$W/copy.app"; echo "with link: exit $?"
rm "$W/copy.app/Contents/Resources"; codesign --force --sign - "$W/copy.app"; echo "without link: exit $?"; codesign -dv --verbose=4 "$W/copy.app" 2>&1 | head -24; ln -s ../.. "$W/copy.app/Contents/Resources"; codesign --verify --verbose=2 "$W/copy.app"; echo "verify after link: exit $?"
say windows
cat > "$W/win.js" <<'J'
ObjC.import('CoreGraphics'); ObjC.import('AppKit');
function run(argv) {
  const pid = Number(argv[0]);
  const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)));
  const mine = list.filter((w) => w.kCGWindowOwnerPID === pid);
  const a = $.NSRunningApplication.runningApplicationWithProcessIdentifier(pid);
  const app = a.isNil ? null : { name: ObjC.unwrap(a.localizedName), id: ObjC.unwrap(a.bundleIdentifier), url: a.bundleURL.isNil ? null : ObjC.unwrap(a.bundleURL.path), active: a.active, launched: a.finishedLaunching, policy: a.activationPolicy };
  return JSON.stringify({ windows: mine.map((w) => [w.kCGWindowOwnerName, w.kCGWindowLayer, w.kCGWindowBounds]), app, front: ObjC.unwrap($.NSWorkspace.sharedWorkspace.frontmostApplication.localizedName) });
}
J
try() { # name, exe, args
  local name="$1"; shift
  say "window: $name"; "$@" --audio-driver Dummy --log-file "$OUT/$name.log" > "$OUT/$name.out" 2>&1 & local pid=$!
  for i in 1 2 3 4 5 6 7 8; do sleep 1; osascript -l JavaScript "$W/win.js" $pid; done
  time osascript -l JavaScript "$W/win.js" $pid
  screencapture -x "$OUT/$name.png"; echo "screencapture exit $?"
  ps -axww -o pid=,comm= | grep -i "claudezombies\|Godot" | grep -v grep; lsappinfo info -only name,bundleid,bundlepath,LSApplicationCategoryType $pid 2>&1 | head
  open -a TextEdit; sleep 3; echo "after TextEdit: $(osascript -l JavaScript "$W/win.js" $pid | sed 's/.*front/front/')"
  osascript -l JavaScript -e "ObjC.import('AppKit'); \$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid).activateWithOptions(3)"; sleep 1; echo "after activateWithOptions: $(osascript -l JavaScript "$W/win.js" $pid | sed 's/.*front/front/')"
  open -a TextEdit; sleep 2; [ -n "$APPB" ] && { open "$APPB"; sleep 2; echo "after open bundle: $(osascript -l JavaScript "$W/win.js" $pid | sed 's/.*front/front/')"; pgrep -fl ClaudeZombies; }
  kill $pid; sleep 1; kill -0 $pid 2>/dev/null && { echo "still there after SIGTERM"; kill -9 $pid; }; wait $pid; echo "exit $?"; pkill -x TextEdit
  grep -a "PROBE\|ERROR\|Metal\|Vulkan\|OpenGL" "$OUT/$name.out" | head -20
}
APPB="$A" try app_default "$A/Contents/MacOS/ClaudeZombies"
APPB="" try bare_default "$G/ClaudeZombies"
APPB="" try editor_opengl "$ED" --path "$G" --rendering-driver opengl3
APPB="$A" try app_opengl "$A/Contents/MacOS/ClaudeZombies" --rendering-driver opengl3
say "arch from a translated parent"; NODE_X64=1; arch -x86_64 /bin/bash -c "'$A/Contents/MacOS/ClaudeZombies' --headless --quit-after 3" 2>&1 | grep "PROBE arch"; arch -x86_64 /bin/bash -c "/usr/bin/arch -arm64 '$A/Contents/MacOS/ClaudeZombies' --headless --quit-after 3" 2>&1 | grep "PROBE arch"
ls -la "$OUT"
