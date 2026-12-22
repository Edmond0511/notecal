// The model looks nothing up, so any link it writes is a guess.
export function stripLinks(text: string): string {
  return text
    .replace(/\[([^\]]+)\]\((?:[^()\s]|\([^()\s]*\))*\)/g, "$1")
    .replace(/\s*\(https?:\/\/[^\s)]+\)|\s*https?:\/\/[^\s)]+/g, "")
    .trim();
}
