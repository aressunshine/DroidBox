cask "droidbox" do
  version "1.0.10"
  sha256 "4a218bc736125c3c7d98ecb4ffc1b4d28885d6683bcc16900ebd85619da5c032"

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
