# /// script
# dependencies = ["websockets"]
# ///
"""Renders the marketing images from scripts/demo/scene.html, a mockup with made-up profiles.

uv run scripts/make-demo-gif.py            docs/demo.gif, for the README
uv run scripts/make-demo-gif.py --cta      docs/demo-cta.gif: repo link and an end card, for sharing
uv run scripts/make-demo-gif.py --social   docs/social-preview.png: upload in the GitHub repository settings
(needs ffmpeg and Google Chrome, which runs headless with a temporary profile)
"""
import asyncio
import base64
import json
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import websockets

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
ROOT = Path(__file__).resolve().parent.parent
SCENE = ROOT / "scripts" / "demo" / "scene.html"
FPS = 25  # GIF delays are whole hundredths of a second
SCALE = 2  # sharp on Retina screens


async def capture(url, size, scale, script, frames, out):
    """Runs script(i) in the page for each frame and saves a PNG of it."""
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as profile:
        chrome = subprocess.Popen(
            [CHROME, "--headless=new", f"--user-data-dir={profile}", "--remote-debugging-port=0", "--no-first-run",
             "--hide-scrollbars", "--force-color-profile=srgb", "about:blank"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            port_file = Path(profile) / "DevToolsActivePort"
            deadline = time.monotonic() + 20
            while not (port_file.exists() and len(port_file.read_text().split()) == 2):
                if time.monotonic() > deadline:
                    sys.exit("Chrome didn't start")
                time.sleep(0.1)
            port, path = port_file.read_text().split()
            async with websockets.connect(f"ws://127.0.0.1:{port}{path}", max_size=None) as ws:
                count = 0

                async def call(method, session=None, **params):
                    nonlocal count
                    count += 1
                    message = {"id": count, "method": method, "params": params}
                    if session:
                        message["sessionId"] = session
                    await ws.send(json.dumps(message))
                    while True:
                        reply = json.loads(await asyncio.wait_for(ws.recv(), 30))
                        if reply.get("id") == count:
                            if "error" in reply:
                                raise RuntimeError(reply["error"])
                            return reply["result"]

                target = (await call("Target.createTarget", url="about:blank"))["targetId"]
                page = (await call("Target.attachToTarget", targetId=target, flatten=True))["sessionId"]
                await call("Emulation.setDeviceMetricsOverride", page, width=size[0], height=size[1],
                           deviceScaleFactor=scale, mobile=False)
                await call("Page.navigate", page, url=url)

                async def evaluate(expression):
                    result = await call("Runtime.evaluate", page, expression=expression, returnByValue=True)
                    if "exceptionDetails" in result:
                        raise RuntimeError(result["exceptionDetails"])
                    return result["result"].get("value")

                while not await evaluate("document.readyState === 'complete' && !!window.seek"):
                    await asyncio.sleep(0.05)
                total = frames if isinstance(frames, int) else round(await evaluate(frames) * FPS)
                for i in range(total):
                    await evaluate(script(i))
                    shot = await call("Page.captureScreenshot", page, format="png")
                    Path(out(i)).write_bytes(base64.b64decode(shot["data"]))
                return total
        finally:
            chrome.terminate()
            chrome.wait()


def main():
    url = SCENE.as_uri() + "?still"
    if "--social" in sys.argv:
        out = ROOT / "docs" / "social-preview.png"
        asyncio.run(capture(url, (1280, 640), 1, lambda i: "social()", 1, lambda i: out))
        print(out)
        return
    if not shutil.which("ffmpeg"):
        sys.exit("ffmpeg not found")
    cta = "--cta" in sys.argv
    flag = "true" if cta else "false"
    out = ROOT / "docs" / ("demo-cta.gif" if cta else "demo.gif")
    with tempfile.TemporaryDirectory() as tmp:
        total = asyncio.run(capture(url, (880, 560), SCALE, lambda i: f"seek({i / FPS}, {flag})", f"duration({flag})",
                                    lambda i: f"{tmp}/f{i:04d}.png"))
        # Flat color needs no dithering, which keeps text clean and the file small.
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-framerate", str(FPS), "-i", f"{tmp}/f%04d.png",
                        "-lavfi", "split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle",
                        "-loop", "0", str(out)], check=True)
    print(f"{out} ({total} frames, {out.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
