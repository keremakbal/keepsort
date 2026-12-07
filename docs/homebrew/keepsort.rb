# DRAFT Homebrew formula. Not published: it belongs in a tap repository (homebrew-<tap>/Formula/keepsort.rb).
# Replace VERSION and SHA256 with the values of the GitHub Release (the .sha256 file next to the archive).
class Keepsort < Formula
  desc "Safe, no-delete cleanup for overgrown macOS Downloads folders"
  homepage "https://github.com/keremakbal/keepsort"
  url "https://github.com/keremakbal/keepsort/releases/download/vVERSION/keepsort-cli-VERSION-macos-universal.tar.gz"
  version "VERSION"
  sha256 "SHA256"
  license "MIT"

  depends_on macos: :ventura

  def install
    bin.install "keepsort"
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/keepsort --version")
  end
end
