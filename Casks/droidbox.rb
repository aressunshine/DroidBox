cask "droidbox" do
  version "1.0.17"
  sha256 "6b5d5b196f2cd974b1f7ad92349284b7e2e070238e24d96f23bb7d307bc9a44a"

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
