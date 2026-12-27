{ pkgs, src }:
let
  inherit (pkgs) lib;
  # CUDA 13 dropped Pascal. The fork calls ggml_get_type_traits_cpu directly,
  # so libllama must link the CPU backend rather than load it as a plugin.
  llama = pkgs.llama-cpp.override {
    cudaSupport = true;
    cudaPackages = pkgs.cudaPackages_12_9;
    cpuArchDynamicDispatch = false;
  };
  # The Nixpkgs build metadata describes ggml-org, and its GPU list omits sm_60.
  keepFlag =
    flag: builtins.match "-D(LLAMA_BUILD_(NUMBER|COMMIT)|CMAKE_CUDA_ARCHITECTURES):.*" flag == null;
in
llama.overrideAttrs (old: {
  pname = "llama-cpp-p100-series";
  version = src.shortRev;
  inherit src;
  doCheck = false;
  # No web UI: skip the unrelated upstream npm dependency tree and build step.
  npmDeps = null;
  preConfigure = "";
  nativeBuildInputs = lib.subtractLists [
    pkgs.nodejs_latest
    pkgs.npmHooks.npmConfigHook
  ] old.nativeBuildInputs;
  cmakeFlags = builtins.filter keepFlag old.cmakeFlags ++ [
    (lib.cmakeFeature "CMAKE_CUDA_ARCHITECTURES" "60")
    (lib.cmakeFeature "LLAMA_BUILD_COMMIT" src.shortRev)
    (lib.cmakeBool "LLAMA_BUILD_UI" false)
  ];
})
