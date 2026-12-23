# The kernel's nzxt-smart2 driver with a pause after each command.
#
# The NZXT RGB & Fan Controller (1e71:2020) loses commands that arrive too close
# together. CoolerControl sets all fans at once, so one of them (fan 2) kept its old
# speed. Measured on 2026-12-22: 20 ms apart still lost some, 50 ms lost none.
{ lib, kernel, kernelModuleMakeFlags }:

kernel.stdenv.mkDerivation {
  pname = "nzxt-smart2-delay";
  inherit (kernel) version src;

  nativeBuildInputs = kernel.moduleBuildDependencies;
  hardeningDisable = [ "pic" ];

  # Only this one file is needed from the kernel source
  unpackPhase = ''
    runHook preUnpack
    if [ -d $src ]; then
      cp $src/drivers/hwmon/nzxt-smart2.c .
    else
      tar -xf $src --wildcards --strip-components=3 '*/drivers/hwmon/nzxt-smart2.c'
    fi
    chmod u+w nzxt-smart2.c
    runHook postUnpack
  '';

  postPatch = ''
    substituteInPlace nzxt-smart2.c \
      --replace-fail '#include <linux/hid.h>' '#include <linux/delay.h>
    #include <linux/hid.h>' \
      --replace-fail '	return ret < 0 ? ret : 0;
    }' '	/* Callers hold drvdata->mutex, so this spaces all commands */
    	msleep(60);
    	return ret < 0 ? ret : 0;
    }'
    echo 'obj-m := nzxt-smart2.o' > Kbuild
  '';

  __structuredAttrs = true;
  makeFlags = kernelModuleMakeFlags ++ [
    "-C" "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
  ];

  buildPhase = ''
    runHook preBuild
    make "''${makeFlags[@]}" M=$PWD modules
    runHook postBuild
  '';

  # Goes to updates/, which depmod prefers over the kernel's own copy
  installPhase = ''
    runHook preInstall
    make "''${makeFlags[@]}" M=$PWD INSTALL_MOD_PATH=$out modules_install
    runHook postInstall
  '';

  meta = {
    description = "nzxt-smart2 hwmon driver that spaces out its commands";
    license = lib.licenses.gpl2Plus;
    platforms = lib.platforms.linux;
  };
}
