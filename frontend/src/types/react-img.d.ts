import "react";

declare module "react" {
  interface ImgHTMLAttributes<T> extends HTMLAttributes<T> {
    /**
     * Lowercase fetchpriority avoids React 18's unknown-DOM-prop warning for
     * camelCase `fetchPriority` while still setting the HTML attribute.
     */
    fetchpriority?: "high" | "low" | "auto";
  }
}
