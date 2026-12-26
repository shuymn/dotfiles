# The official release binary. nixpkgs trails upstream by weeks and builds with
# other features than upstream tests, and mise breaks when the registries and
# signing services it talks to change.
{
  lib,
  stdenvNoCC,
  fetchurl,
  installShellFiles,
}:

let
  # Renovate moves the tag and the digest of the release asset together.
  tag = "v2026.12.17";
  sha256 = "724274b42e33c104086a3c8b887f2272e6ed2e0deff399b8dab142645e808e4b";
in
stdenvNoCC.mkDerivation {
  pname = "mise";
  version = lib.removePrefix "v" tag;

  src = fetchurl {
    url = "https://github.com/jdx/mise/releases/download/${tag}/mise-${tag}-macos-arm64.tar.gz";
    inherit sha256;
  };

  nativeBuildInputs = [ installShellFiles ];

  dontConfigure = true;
  dontBuild = true;
  # Stripping would invalidate the code signature, and macOS kills unsigned arm64 binaries.
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 bin/mise $out/bin/mise
    installManPage man/man1/mise.1

    export HOME=$TMPDIR
    installShellCompletion --cmd mise \
      --bash <($out/bin/mise completion bash) \
      --fish <($out/bin/mise completion fish) \
      --zsh <($out/bin/mise completion zsh)

    mkdir -p $out/lib/mise
    touch $out/lib/mise/.disable-self-update

    runHook postInstall
  '';

  meta = {
    description = "Front-end to your dev env";
    homepage = "https://mise.jdx.dev";
    license = lib.licenses.mit;
    mainProgram = "mise";
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
