import "@testing-library/jest-dom/vitest";
import { configure } from "@testing-library/dom";

// findBy*/waitFor give up after 1 s by default. On the loaded CI runner a cold
// first render, a debounce or a mocked request settling can take longer, and
// the test then fails with "Unable to find" though the UI is right. 5 s for
// every wait, set once here instead of file by file.
configure({ asyncUtilTimeout: 5_000 });

// jsdom lays nothing out, so it has no scrolling: its window.scrollBy only logs
// "Not implemented: Window's scrollBy() method". Editors (ProseMirror scrolls the caret into
// view) call it on every change; a no-op keeps test output free of that noise.
if (typeof window !== "undefined") {
  window.scrollBy = () => undefined;
}
