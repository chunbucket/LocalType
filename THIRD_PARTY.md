# Third-party software and models

LocalType uses [FluidAudio 0.18.7](https://github.com/FluidInference/FluidAudio/tree/0.18.7) under Apache License 2.0. The packaged app includes the dependency's license and third-party notices in Contents/Resources/Licenses.

The offline release includes [NVIDIA Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3), converted to [Core ML by FluidInference](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml) with an INT8 encoder. The model is licensed under [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/). LocalType bundles the runtime files from FluidAudio's download without further changes to the weights. No endorsement is implied.
