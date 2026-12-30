export type FoodKind = "generic" | "dish" | "packaged" | "restaurant";

export interface Macros {
  kcal: number;
  protein: number;
  fat: number;
  carbs: number;
  fiber?: number;
  sugar?: number;
  sodium?: number;
  potassium?: number;
}

export type Stated = Partial<Pick<Macros, "kcal" | "protein" | "fat" | "carbs">>;

/** One food from the entry, with the AI's own estimate for the whole amount eaten. */
export interface LookupFood {
  name: string;
  brand: string | null;
  kind: FoodKind;
  query: string;
  amount: string | null;
  count: number;
  grams: number;
  estimate: Macros;
  brandDomain: string | null;
  /** Totals the person gave in their own text. */
  stated?: Stated;
}

export type SourceTier = "official" | "government" | "uk" | "fatsecret" | "community";

/** A database entry or page that may describe the food. */
export interface Candidate {
  id: string;
  tier: SourceTier;
  name: string;
  brand: string | null;
  /** Page a person can open to check the number. */
  url: string;
  basis: "100g" | "100ml" | "item";
  macros: Partial<Macros> & { kcal: number };
  servingGrams: number | null;
  /** What one item is, such as "1 bowl". */
  servingName?: string;
  portions: { label: string; grams: number }[];
}
