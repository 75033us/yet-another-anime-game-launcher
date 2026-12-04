import {
  exec,
  fileOrDirExists,
  forceMove,
  log,
  removeFileIfExists,
  resolve,
} from "@utils";
import { join } from "path-browserify";

// Puts the locally built winemac.so (wine-patches/, honours YAAGL_APP_ICON) back
// after a distribution install has unpacked a fresh Wine. The binary is not in
// this repo or the app: it is read from the launcher data folder, and used only
// when the unpacked stock file and the stored copy are exactly the expected ones.
export const NEUTRAL_DRIVER_DISTRO_ID = "11.0-1-crossover-signed-experimental";
export const NEUTRAL_DRIVER_SHA256 = {
  stock: "61ab4fabe3beb557f87e806224dd3e84ead33a1c8b096b29e930cb7513e601e0",
  patched: "912ea8e542f96d10c36a97597a0e622632d14adc7dde1a195cb3ba1125d3993b",
};
const PATCHED_COPY = "./neutral-driver/winemac.so";
const DRIVER_IN_WINE = "lib/wine/x86_64-unix/winemac.so";

async function sha256File(path: string) {
  const { stdOut } = await exec(["/usr/bin/shasum", "-a", "256", path]);
  return stdOut.trim().split(/\s+/)[0];
}

// Returns what happened, as the text of the log line.
async function replaceDriver(
  target: string,
  staged: string,
  expected: typeof NEUTRAL_DRIVER_SHA256
) {
  const kept = "kept the stock winemac.so:";
  const source = resolve(PATCHED_COPY);
  if ((await sha256File(target)) !== expected.stock) {
    return `${kept} the unpacked file is not the expected one`;
  }
  if (!(await fileOrDirExists(source))) {
    return `${kept} no patched copy at ${source}`;
  }
  // Hash the staged copy, so the bytes that were checked are the bytes moved in.
  // No "cp -p": it would carry a Finder lock over, and a locked file in wine/
  // cannot be moved into place or removed by the next install.
  await exec(["/bin/cp", source, staged]);
  if ((await sha256File(staged)) !== expected.patched) {
    return `${kept} unexpected hash for ${source}`;
  }
  await forceMove(staged, target);
  return "installed the patched winemac.so";
}

// Never throws: whatever goes wrong, the stock driver stays and the install goes on.
export async function applyNeutralDriver(
  distroId: string,
  wineDir: string,
  expected = NEUTRAL_DRIVER_SHA256
): Promise<void> {
  if (distroId !== NEUTRAL_DRIVER_DISTRO_ID) return;
  const target = join(wineDir, DRIVER_IN_WINE);
  const staged = `${target}.neutral-new`;
  let outcome: string;
  try {
    outcome = await replaceDriver(target, staged, expected);
  } catch (e) {
    outcome = `kept the stock winemac.so: ${
      e instanceof Error ? e.message : JSON.stringify(e)
    }`;
  }
  try {
    await removeFileIfExists(staged);
  } catch {
    // A leftover temporary file is harmless; Wine does not load it.
  }
  try {
    await log(`neutral driver: ${outcome.replace(/\s+/g, " ")}`);
  } catch {
    // Logging must not break the install either.
  }
}
