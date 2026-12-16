cask "droidbox" do
  version "1.0.13"
  sha256 "17cb74c71821050dc81d7ce77109ae2fe987f09b0ad32b0a4ee6c9a7a76fde07"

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
