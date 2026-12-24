#!/bin/zsh
# house.sh folder [passes]   Traces the icon of Storey: a house of two storeys, cut open. icon.png is for every size from 48 up, and small.png comes closer and leaves out what small sizes can't show.
here=${0:a:h}; out=${1:a}; n=${2:-460}; w=${3:-2048}; mkdir -p $out
base='"uCam":[0.26,0.20,3.3],"uAt":[0.012,0.0,0],"uSky":0.86,"uLamp":40,"uDepth":0.42,"uThick":0.112,"uPlain":0,"uWall":[0.011,0.098,0.073],"uFloor":[0.007,0.058,0.044],"uBody":[0.90,0.81,0.66]'
one() { echo "{\"frag\":\"house.frag\",\"tex\":{},\"base\":{\"n\":$n,\"e\":1},\"jobs\":[{\"out\":\"$1.png\",\"w\":$2,\"h\":$2,\"u\":{$base,$3}}]}" > $out/$1.json; node $here/trace.mjs $out/$1.json $out 2>&1 | grep -v Warning; rm $out/$1.json; }
one icon $w '"uFov":0.250'
[[ $w == 2048 ]] && w=768
one small $w '"uFov":0.226,"uThick":0.150,"uPlain":1,"uCam":[0.16,0.14,3.3],"uAt":[0.006,0.012,0],"uLamp":52'
# Android cuts its own shape out of the middle, so there the house stands further away.
one wide 648 '"uFov":0.372'
