{
  flake.modules.nixos.rdatar =
    { config, lib, ... }:
    let
      ifTheyExist = groups: lib.filter (group: lib.hasAttr group config.users.groups) groups;

      sshKeys = [
        # ML-DSA-44 + Ed25519 (2026-12-09). The ed25519 keys below go once these work everywhere.
        "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVA3mCwsnnz4IuCNskiLvLGPwpvA3AUy4NSmfk/lYvi0x4p9m9SA+OUt1MQ6nzfxVshifoGgO/Pd54boArmvNaAvJqtKjWhbJAY4AjIxoynGJeWUzKKFCp12h1DbrkRS5gq/SbcQTM5CSB0DaxF917WmLrRTEijCM3cz9AmqH1b95Gb85Z7uopaT/FnrERR2MA98FdkcGBCtt+1AXhVmWQxXfp/TjjLXNw6lGzYH8JzPWeusYRMYIa9ZdM3eyrP8WYGnWttKqkwHgxs8h4xK89JfPQuF5KQ8AnFw7AtUKJYD/WsmU+NqzGB2cme6Q1SChoGeNwTIjoe7YhQki2Kov6T6gYRSYb0rwEnYCaaqdk5rDMyTNRCSE4/wgEVTuM6aFnWuGV+9Ybut1o3sn7S4fJu4AAmE96cPB9QmuR9d2Uss56tVHQQDCCtbLVs7cuchryJOnKfDlcTros5aRrMVQ28dKqb/3aLyM/cp3eHYHCVl8O+tUpOsKv3Dl+DEPFves8EGkpuoS7anqphruOaBA6hvGlJg8ej/K1s3OLPTFZMZgB4IAvCYDaIs+zuwwm+27y88BZ1T7bJsEWvVm6ZfsbwHYdqfzUCahMi5KbvThfE3GmRmQU6yohN0IgiHLMG3Jy+3Awf/QjXx9uIZGirMSzRFZzhNgiRXaJGcsjgEOrzt6FaJiMjBZ6FSKj66XOpSLNmNnpNp5LN0wFTr882F2HXHbjYZW6h522eM61Z3EWJMKlK9YckaD8Ev2RnvkVXop5G8WRscuOqT3gNh2qZDGF8K/0j6FxKuc+yVMmfZ8IRb+TactGKxWOWeMJLyHtxmx7hfTvHzWb0mSbqa5lwWAOcSOzcYywIoUF2kCPbHIlLytqTTwzklr9wSYtJYoMF1fNTK4Hn/kFE0Mqj4EvWLD4gXC6tsXL6o3x7Fhxx+VwmaVwjHx3q14mgOnA7AHx4DjLYQP+3IEpOnLwDEfh01F9uqEgjr+zrvJ6SWoLxqAweDtKpE56XM3+UgUmyNmtWqf4HArlrZTggrjjpFbRuWTVXD3a740YIkNr4/XVgYOha6oPUwRBqNRNcSWKZ5CvZak8abdRfHxGDQVWJAAFSS4hNyaHmNLPwY39SsN2qVVkBHVMtwDaX0HollzAPgFcNLgsWUdXTWagzupF3KwHuRTP/06RmElRGFJJ94E7hVig7ERNpChc/sNDi3efA3hfZ72l2hEXaCnqJzLx3xhJO7hvlHB3d6OOhPnbkmKaRHZj+dLDc52AaMxOVtmJSIMSiu2e8p6pYfT30ngvkwzmmKPFdf3KmPlVZ3b4bRzaM6CX39nOyugQUQs0Hc7S3Rzo+2XDcBkp2oGSad5R0jV5rqp3p38yWbphU/Lx1DwbSpXTlAVdYQsLqaLb0mHmor+fOLtsNklzcTFLXI5DJmDVvBzEqx3uMIBFPH3bPee/+YK2S8lazhT7PPdCmDvNDGovuYz+kDhJpU6ytPKKKxu4mN+bsbJ6aCUYxA11kMvXjQfe2gvzoDyon7vS/nrvccNF2bqmEL9NXFGDY4fDjQ5igal3VL+DxdId2hYrIkVx8jwLoJcR+bvC5U7wCb/QA2zsGnXF8OAy4eH4zrLZQs+IGwcVX80vGdlF75hTothix9jVI2e7PP+20mzBw/iGjI/K5FNjqkMX0vOv6qXrEfqKqDn2vhQITWLl1InxV6aF7e7zaFaPITB3YYkvEViNiwX9i9bi+il+YpMbyyvXmjs2dYwmCbhMIyaHw+t4zvNAztgINurqvg4G6+RYs7QAJh+LSmO+h me@rohandatar.com" # Mac
        "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAAwdA5E9rR5HmHCEs8DTSskdWu4L07230vAS+Py1Y89mmBihOWg9575Cm26TD4zR+jsad3Wa1U+iukBWp9CO6JG7FkA6yVC8FHDtwus1UwOj9OlWwf2vANkd9S4c/JR9frvZ9DccHqVQg+9hHwxDwPPx6ZL6J/y6996JD/k58Xbk1RWHFf97zApCzuKStniya6NeQIRd9xoAoBTW4ez6D7WBCAYFkcc29nyYkir9xJX1W3yu0Sy/fc9lvjUuC8UhCNzZq9QHLnR40UQ+SgrhRMYEGSv73JYNQKVYGX4Rp/17feYvlY/RIIkx0xwiLtma2VWzQvUmrdWMhyrG9NIKWMTbM0wzzbBhNCfstrD7/M8lodjdKR5TGi0m36MdKuqGGMV1Giz0jVespC80fIoA4Xb+r+TyAex/XgtFJalDQ6Gu+Gwb/jDSq5qxfX5rvtkeY4yh8uKp6c2JuLajqNrK7RMhF8zEUDLevZW4iKI0PIiw+rP67QVFctZWHDUBKQ0RFFk1FrSQqRPyRjxoM+MGrGKYiK9/YHDYtJPv2O5ytIkL/8IuWD5Bkr5Vr7QAvaTojW+lIePFc839AWptwhmhhz2RAPfpn46/KyKqi8koIRt3TMhB4Rt7dazqrtBCqi/SwXssXPkWIwJ5wZmIZ1EMC8FSuRigZr8fNjLIC9BEYaBocT9OXeT46GH7Xq3EygAJNQ1/HzpOXt1VTZCY7StSM7OqB6KxRJxtD85QgGqUtiBp1G88/rhIKSsIB5IawskG0RFatAN3CAKKYxBlbQ7tPJSlf4FtB8LAZu0c0W84mcX6GSjENYBcHuDVc3Ovy58XEI7UpZf5LWB6cBjvbdsBzLCMeHrGd4Efwi9Kl5NV+y5stQ4qAnkQNR028gGoJwsJk5xPdtcHnr/WjC2CAy6yZv7SJZSfw3RgUum7OOpLPz9DR5GCUYiEqPivSRDA7QuZYOuPg5r7satxR1eBCClPyNLpUcDpXe353fdU1OetQExDWVQdDsZSNBYo9vfnSVP/ARO4jC+1Jg95evsxY0PrR6z4OU56Ep+2sT7VOH0ndTXm8kb140FAZluvz1TyZYfD5P+oQghEe05jmsdpWuAI16hhTgAkXZohM0Z1r72D1y+Yph/VIQYMkXAeocGTt3uhGO/18Z/s5WsV6HNSRSWk0WR2++MTU9JBOqmKPuOWS/yoyAN4CetpLRPoRXbQsXfRHMHfvfpcO/GKfqrLz0E8cXIIpG4DVMjObmR883FjY4UTm7AS0ILY9TX2mlp0AJKvNzamAq6dGpeInogzBQbdtJDy+rnebQrmNUUnbohSKtK1dCkVFWcCylZmgbQVcmM/58XFt/P7ehJgfWjPn7J9vkSDtYIhQAtuX5+dyNGrHKvlsS1YAuU995+2aKzxm4w7g8/fd69VCeOL0yPLihb34REDZvJu7c3o8KF6bQkFTT3TlIox5tctFvUCyMnFBbAsfzv61K2athsucIf08wet73beedQ8RqXwOaV3EP3wPFMTHhXIM09TmLAhG+yFLicycvBKMpVO5FjlJWhGUezGSn6YP4S0pql5iDFaP1Qj1cPhwDY6VAOxyqJwa+6NVwx/pA5//tFgvTBBQ0gz15EzbhQIQaH+ZsLcEdHR3f/AQe4+0u31ONtXMsnb/IFUS8KV0QKoEzS3BBIX4YhNR2XIRxi8AfUw3bRG3hBi0NrHYElGn9ghp6xaFstSfIRRw0WzLqBVw7Sx7RkDB0I9KO0s9jbxGoVgrcAQc7CfAiHfr8/WZyv7L95v1Wi56ZQE/LcPW me@rohandatar.com" # desktop
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFYDkyHobLUDOAkNqHxcOkVScdCclKG6m6Az7OT/NAd3"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIB2wVTZEDwBCIvmTEiKj3pUmhOR+W9qknzbVTXhM25h6"
      ];
    in
    {
      users.users.rdatar = {
        shell = "/run/current-system/sw/bin/bash";
        home = "/home/rdatar";
        uid = lib.mkDefault 1000;
        isNormalUser = true;
        extraGroups = [
          "wheel"
          "nix"
        ]
        ++ ifTheyExist [
          "network"
          "networkmanager"
          "systemd-journal"
          "audio"
          "pipewire"
          "video"
          "input"
          "power"
          "wireshark"
          "docker"
          "podman"
          "git"
          "libvirtd"
        ];
        openssh.authorizedKeys.keys = sshKeys;
      };

      users.users.root.openssh.authorizedKeys.keys = sshKeys;
    };
}
