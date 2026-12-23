'use strict';
const fs = require('fs');

/**
 * Deletes a file if it is there. Not fs.rmSync: on Windows some Node versions (24.13 is one) do nothing, without an
 * error, when the path has a letter outside ASCII in it, and the player's own name is often part of the path.
 */
function removeFile(file) {
  try { fs.unlinkSync(file); } catch (e) { if (e.code !== 'ENOENT') throw e; }
}

module.exports = { removeFile };
