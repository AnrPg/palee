// Runs before the app's own code in the browser (Next.js instrumentation-client).
// The app is compiled for iOS 15 (package.json "browserslist"), but compiling
// does not add the newer built-ins it calls: they are filled in here first.
import { installLegacyPolyfills } from "@/lib/legacy-polyfills";

installLegacyPolyfills();
