/* standards_test.mjs
   The house style gate, run with: node tests/standards_test.mjs

   The writing rules (no em or en dashes, no contractions, no blocked
   words, American spelling) come from house-standards/, the copy every
   app carries, and standards.config.json names the files they cover.
   This file adds one rule of Tessera's own: at least fifteen percent of
   the lines in a source file are comments, counting only lines that
   hold something. A rule that lives only in someone's memory survives
   until the first hurried commit, which is the reason this file exists
   rather than a paragraph in CONTRIBUTING.md saying the same thing. */

import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, extname } from "node:path";
import { run } from "../house-standards/standards.mjs";

const COMMENT_FLOOR = 0.15;

/* Directories with nothing of ours in them, or with content that is not
   ours to hold to a writing standard. */
const SKIP_DIRECTORIES = [".git", "node_modules", "docs", "icons", "data", "house-standards"];

/* The license text is quoted from PolyForm and the citation file is
   machine written, so neither is held to the comment floor. */
const SKIP_FILES = ["LICENSE.md", "CITATION.cff"];

const SOURCE_EXTENSIONS = [".R", ".r", ".js", ".mjs", ".css"];
const PROSE_EXTENSIONS = [".md", ".yml", ".yaml", ".sh"];

const failures = [];
let filesChecked = 0;

function walk(directory) {
  const found = [];
  readdirSync(directory).forEach(function (entry) {
    if (SKIP_DIRECTORIES.includes(entry) || SKIP_FILES.includes(entry)) return;
    const path = join(directory, entry);
    if (statSync(path).isDirectory()) {
      found.push(...walk(path));
      return;
    }
    const extension = extname(entry);
    if (SOURCE_EXTENSIONS.includes(extension) ||
        PROSE_EXTENSIONS.includes(extension) ||
        entry === "DESCRIPTION" || entry === "NOTICE") {
      found.push(path);
    }
  });
  return found;
}

/* Counts comment lines against lines that hold anything at all. Blank
   lines are excluded from both sides, so whitespace can neither help
   nor hurt a file's standing. */
function commentDensity(path, text) {
  const extension = extname(path);
  const lines = text.split("\n");
  let comments = 0;
  let code = 0;
  let inBlock = false;
  lines.forEach(function (raw) {
    const line = raw.trim();
    if (line === "") return;
    if (extension === ".R" || extension === ".r") {
      if (line.startsWith("#")) comments += 1;
      else code += 1;
      return;
    }
    if (inBlock) {
      comments += 1;
      if (line.includes("*/")) inBlock = false;
      return;
    }
    if (line.startsWith("/*")) {
      comments += 1;
      if (!line.includes("*/")) inBlock = true;
      return;
    }
    if (line.startsWith("//")) {
      comments += 1;
      return;
    }
    code += 1;
  });
  const total = comments + code;
  return { comments: comments, total: total, share: total === 0 ? 1 : comments / total };
}

const root = new URL("..", import.meta.url).pathname;
const config = JSON.parse(readFileSync(join(root, "standards.config.json"), "utf8"));
const lexicon = JSON.parse(readFileSync(join(root, "house-standards", "lexicon.json"), "utf8"));
run(root, config, lexicon).forEach(function (finding) {
  failures.push(finding);
});

walk(".").forEach(function (path) {
  filesChecked += 1;
  if (!SOURCE_EXTENSIONS.includes(extname(path))) return;
  const density = commentDensity(path, readFileSync(path, "utf8"));
  if (density.share < COMMENT_FLOOR) {
    failures.push(path + ": comments are " +
      (density.share * 100).toFixed(1) + " percent of " +
      density.total + " lines, floor is " +
      (COMMENT_FLOOR * 100).toFixed(0));
  }
});

if (failures.length === 0) {
  console.log("ok   standards: " + filesChecked + " files clear");
  process.exit(0);
}

console.log("FAIL standards: " + failures.length + " problems in " +
  filesChecked + " files");
failures.forEach(function (line) { console.log("  " + line); });
process.exit(1);
