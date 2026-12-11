// Packages Cyberdeck Chat.
//   node scripts/package.mjs linux arm64   -> release/cyberdeck-chat-linux-arm64.tar.gz  (Raspberry Pi 5, 64-bit Pi OS)
//   node scripts/package.mjs darwin        -> release/Cyberdeck Chat-darwin-<arch>/        (a Mac, for testing)
import { packager } from "@electron/packager";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";

const platform = process.argv[2] || "linux";
const arch = process.argv[3] || (platform === "linux" ? "arm64" : process.arch);

const [dir] = await packager({
  dir: ".",
  out: "release",
  overwrite: true,
  platform,
  arch,
  name: platform === "linux" ? "cyberdeck-chat" : "Cyberdeck Chat",
  executableName: "cyberdeck-chat",
  appBundleId: "local.cyberdeck.chat",
  asar: true,
  prune: true,
  ignore: [/^\/src/, /^\/public/, /^\/release/, /^\/scripts/, /^\/\.claude/, /\.ts$/, /tsconfig/, /components\.json/, /index\.html$/],
  extendInfo: {
    NSMicrophoneUsageDescription: "Cyberdeck Chat records your voice only while you hold the mic open, and sends it to your own Pi to be turned into text.",
  },
});

if (platform === "linux") {
  fs.copyFileSync("scripts/icon.png", path.join(dir, "cyberdeck-chat.png"));
  fs.copyFileSync("scripts/install.sh", path.join(dir, "install.sh"));
  fs.chmodSync(path.join(dir, "install.sh"), 0o755);
  const tgz = path.join("release", `cyberdeck-chat-linux-${arch}.tar.gz`);
  execFileSync("tar", ["--no-xattrs", "-czf", tgz, "-C", "release", path.basename(dir)], {
    stdio: "inherit",
    env: { ...process.env, COPYFILE_DISABLE: "1" }, // no macOS metadata in the archive
  });
  console.log("Built:", tgz);
} else {
  if (platform === "darwin") execFileSync("codesign", ["--force", "--deep", "--sign", "-", path.join(dir, "Cyberdeck Chat.app")], { stdio: "inherit" });
  console.log("Built:", dir);
}
