cask "droidbox" do
  version "1.0.2"
  sha256 "ea95264938073928ab04a223c577a7591fb31a4121d164971821b0263fe20f3a"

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
