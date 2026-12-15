
import { timelockEncrypt, timelockDecrypt, mainnetClient, roundAt, defaultChainInfo, Buffer } from "tlock-js";
const client = mainnetClient();
// Encrypts text so it can only be opened once drand reaches the round for `unlockMs`.
export async function seal(text, unlockMs) {
  const round = roundAt(unlockMs, defaultChainInfo);
  const ct = await timelockEncrypt(round, Buffer.from(text, "utf8"), client);
  return JSON.stringify({ round, ciphertext: ct });
}
export async function open(ciphertext) {
  const b = await timelockDecrypt(ciphertext, client);
  return b.toString("utf8");
}
