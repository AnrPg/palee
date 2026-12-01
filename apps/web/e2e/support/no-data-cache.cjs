// The data cache of the production build Playwright serves (next.config.ts,
// PALEE_E2E): nothing is kept. Specs stub different answers for the same API
// path (two specs serve their own box under one slug), and a server read
// cached for a minute (`next: { revalidate: 60 }`) handed one spec the other's
// box. The dev server keeps no such cache between requests.
module.exports = class NoDataCache {
  async get() {
    return null;
  }
  async set() {}
  async revalidateTag() {}
  resetRequestCache() {}
};
