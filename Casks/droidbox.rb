cask "droidbox" do
  version "1.0.10"
  sha256 "4a218bc736125c3c7d98ecb4ffc1b4d28885d6683bcc16900ebd85619da5c032"

  url "https://github.com/aressunshine/DroidBox/releases/download/v#{version}/DroidBox.dmg"
  name "DroidBox"
  desc "Lightweight native macOS Android emulator manager"
  homepage "https://github.com/aressunshine/DroidBox"

  depends_on macos: ">= :sonoma"

  app "DroidBox.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-cr", "#{appdir}/DroidBox.app"],
                   sudo: false
  end

  zap trash: [
    "~/Library/Application Support/DroidBox",
    "~/Library/Preferences/com.droidbox.app.plist",
  ]
end
