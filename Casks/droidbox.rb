cask "droidbox" do
  version "1.0.16"
  sha256 "679709a972e3b70e5120dbf8e71b6ababc310673a82e9310aab5f0b96f8604f5"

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
