Builds Resources/timelock.js, the bundled drand timelock (tlock-js) the app runs in a hidden WKWebView.

    npm i tlock-js esbuild
    npx esbuild bridge.js --bundle --platform=browser --format=iife --global-name=Timelock --minify --outfile=../Resources/timelock.js

Checked against the real drand quicknet: a capsule sealed for a past time opens; one sealed 90 days out refuses
with "too early to decrypt".
