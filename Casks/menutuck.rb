# Homebrew cask template. Host this file in a tap repo named
# homebrew-tap (so users run: brew install --cask SAIF0709/tap/menutuck),
# and update version + sha256 for each GitHub Release.
cask "menutuck" do
  version "1.2.9"
  sha256 "9da9e3c4acb170c146e5f95269fb3e8d06a76057e3e990ea8ba34d4288436ce2"

  url "https://github.com/SAIF0709/menutuck/releases/download/v#{version}/MenuTuck.zip"
  name "MenuTuck"
  desc "Hide menu bar icons behind a chevron"
  homepage "https://github.com/SAIF0709/menutuck"

  app "MenuTuck.app"

  zap trash: "~/Library/Preferences/local.menutuck.app.plist"
end
