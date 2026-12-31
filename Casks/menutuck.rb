# Homebrew cask template. Host this file in a tap repo named
# homebrew-tap (so users run: brew install --cask SAIF0709/tap/menutuck),
# and update version + sha256 for each GitHub Release.
cask "menutuck" do
  version "1.1.2"
  sha256 "REPLACE_WITH_SHA256_OF_MenuTuck.zip"

  url "https://github.com/SAIF0709/menutuck/releases/download/v#{version}/MenuTuck.zip"
  name "MenuTuck"
  desc "Hide menu bar icons behind a chevron"
  homepage "https://github.com/SAIF0709/menutuck"

  app "MenuTuck.app"

  zap trash: "~/Library/Preferences/local.menutuck.app.plist"
end
