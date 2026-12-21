cask "droidbox" do
  version "1.0.18"
  sha256 "0f13bcb22ae17f3900346d9129b25a1a53951ec710f29aeb4bc59c56dcd5d87b"

  url "https://github.com/aressunshine/DroidBox/releases/download/v#{version}/DroidBox.dmg"
  name "DroidBox"
  desc "Lightweight native Android emulator and ADB manager"
  homepage "https://github.com/aressunshine/DroidBox"

  depends_on macos: :sonoma

  app "DroidBox.app"

  postflight_steps do
    run "/usr/bin/xattr", args: ["-cr", "/Applications/DroidBox.app"]
  end

  zap trash: [
    "~/Library/Application Support/DroidBox",
    "~/Library/Preferences/com.droidbox.app.plist",
  ]
end
