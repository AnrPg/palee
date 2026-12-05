"use client";

import "maplibre-gl/dist/maplibre-gl.css";

import * as maplibregl from "maplibre-gl";
import { useEffect, useRef } from "react";

import { mapStyleUrl } from "@/lib/map-style";
import { followMapTheme } from "@/lib/map-theme";

maplibregl.setWorkerUrl(new URL("maplibre-gl/dist/maplibre-gl-worker.mjs", import.meta.url).href);

/**
 * A message's location drawn the way «Γύρω μου» draws places (ADR-1090):
 * a still map with one pin; a live location's pin follows its updates.
 */
export default function LocationPreviewMap({ lat, lng, live = false }: { lat: number; lng: number; live?: boolean }) {
  const container = useRef<HTMLDivElement>(null);
  const map = useRef<maplibregl.Map | null>(null);
  const marker = useRef<maplibregl.Marker | null>(null);
  const start = useRef<[number, number]>([lng, lat]);

  useEffect(() => {
    if (!container.current) return;
    let instance: maplibregl.Map;
    try {
      instance = new maplibregl.Map({
        container: container.current,
        style: mapStyleUrl(),
        center: start.current,
        zoom: 15,
        interactive: false,
        attributionControl: { compact: true },
      });
    } catch {
      // No WebGL2: the card still shows the place's name and the maps link.
      return;
    }
    const stopTheme = followMapTheme(instance);
    const element = document.createElement("div");
    element.className = "palee-map-pin";
    element.dataset.selected = "true";
    const dot = document.createElement("span");
    dot.className = "palee-map-pin__dot";
    element.append(dot);
    marker.current = new maplibregl.Marker({ element, anchor: "bottom" }).setLngLat(start.current).addTo(instance);
    map.current = instance;
    return () => {
      stopTheme();
      instance.remove();
      map.current = null;
      marker.current = null;
    };
  }, []);

  useEffect(() => {
    marker.current?.setLngLat([lng, lat]);
    map.current?.easeTo({ center: [lng, lat], duration: live ? 600 : 0 });
  }, [lat, lng, live]);

  return <div ref={container} aria-hidden="true" className="h-full w-full" />;
}
