cask "reicast" do
  version "1.1.0"
  sha256 "32c058a14406dbb419e1019d01f15e7b1772c0a9c7828d51c21ac4f357168343"

  url "https://github.com/nitsas/reicast/releases/download/v#{version}/Reicast-#{version}-macOS.dmg"
  name "Reicast"
  desc "Fast native macOS app launcher, switcher, and calculator without clipboard hooks"
  homepage "https://nitsas.github.io/reicast/"

  depends_on macos: ">= :ventura"

  app "Reicast.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Reicast.app"]
  end

  zap trash: "~/Library/Application Support/Reicast"
end
