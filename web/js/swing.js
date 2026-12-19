/*
 * swing.js – MEGAMIND Multi-Markt (Forex + Rohstoffe, Daytrading 1h und Swingtrading 4h/1D). Browser: window.TOISwing · Node: module.exports
 * (Markt-Liste; die Logik folgt in diesem Modul.)
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOISwing = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  // eToro-Symbol (internalSymbolFull) je Markt; alt = weitere Schreibweisen, die der Server bei der Instrumentsuche probiert.
  // lev = eToro-Höchsthebel für Privatkunden (ESMA): Forex-Majors 30, übrige Forex/Gold 20, andere Rohstoffe 10.
  const MARKETS = {
    EURUSD: { etoro: "EURUSD", kind: "Forex", name: "EUR/USD", lev: 30, usd: { base: "EUR", quote: "USD" } },
    GBPUSD: { etoro: "GBPUSD", kind: "Forex", name: "GBP/USD", lev: 30, usd: { base: "GBP", quote: "USD" } },
    USDJPY: { etoro: "USDJPY", kind: "Forex", name: "USD/JPY", lev: 30, usd: { base: "USD", quote: "JPY" } },
    AUDUSD: { etoro: "AUDUSD", kind: "Forex", name: "AUD/USD", lev: 20, usd: { base: "AUD", quote: "USD" } },
    USDCAD: { etoro: "USDCAD", kind: "Forex", name: "USD/CAD", lev: 30, usd: { base: "USD", quote: "CAD" } },
    USDCHF: { etoro: "USDCHF", kind: "Forex", name: "USD/CHF", lev: 30, usd: { base: "USD", quote: "CHF" } },
    NZDUSD: { etoro: "NZDUSD", kind: "Forex", name: "NZD/USD", lev: 20, usd: { base: "NZD", quote: "USD" } },
    EURGBP: { etoro: "EURGBP", kind: "Forex", name: "EUR/GBP", lev: 30, usd: { base: "EUR", quote: "GBP" } },
    EURJPY: { etoro: "EURJPY", kind: "Forex", name: "EUR/JPY", lev: 30, usd: { base: "EUR", quote: "JPY" } },
    GBPJPY: { etoro: "GBPJPY", kind: "Forex", name: "GBP/JPY", lev: 30, usd: { base: "GBP", quote: "JPY" } },
    GOLD: { etoro: "GOLD", kind: "Rohstoff", name: "Gold", lev: 20, usd: { base: "XAU", quote: "USD" } },
    SILVER: { etoro: "SILVER", kind: "Rohstoff", name: "Silber", lev: 10, usd: { base: "XAG", quote: "USD" } },
    OIL: { etoro: "OIL", kind: "Rohstoff", name: "Öl (WTI)", lev: 10, usd: { base: "OIL", quote: "USD" } },
    BRENT: { etoro: "OILBRENT", alt: ["BRENT", "UKOIL", "BRENTOIL"], kind: "Rohstoff", name: "Öl (Brent)", lev: 10, usd: { base: "OIL", quote: "USD" } },
    NATGAS: { etoro: "NATGAS", alt: ["NGAS", "NATURALGAS"], kind: "Rohstoff", name: "Erdgas", lev: 10, usd: { base: "NG", quote: "USD" } },
    COPPER: { etoro: "COPPER", alt: ["HG"], kind: "Rohstoff", name: "Kupfer", lev: 10, usd: { base: "HG", quote: "USD" } },
    PLATINUM: { etoro: "PLATINUM", alt: ["XPTUSD"], kind: "Rohstoff", name: "Platin", lev: 10, usd: { base: "XPT", quote: "USD" } },
    PALLADIUM: { etoro: "PALLADIUM", alt: ["XPDUSD"], kind: "Rohstoff", name: "Palladium", lev: 10, usd: { base: "XPD", quote: "USD" } },
  };
  return { MARKETS };
});
