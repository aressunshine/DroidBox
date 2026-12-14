cask "droidbox" do
  version "1.0.7"
  sha256 "86af2525fb340a1e5d42bb68dd4e5eb73c847d0cbafb52a80468d592e8650569"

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
