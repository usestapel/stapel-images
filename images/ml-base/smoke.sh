# ml-base smoke — run inside the image by ci/build.sh (`sh -s`).
#
# Not `import torch` alone: importing torch and never running an op is how a
# broken BLAS or a wheel built for another CPU baseline stays hidden.
set -eu
python -c "import torch, torchaudio; print('torch', torch.__version__, 'torchaudio', torchaudio.__version__); print('cuda', torch.cuda.is_available()); print(torch.rand(4,4).mm(torch.rand(4,4)).sum().item())"
v=$(ffmpeg -version); echo "$v" | head -1
