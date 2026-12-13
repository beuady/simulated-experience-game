// The game's data shapes. Small entities are typed; `Loose` is for objects built
// field by field where a full type would only be bookkeeping for now.
export type Loose = any;

/** One data/config.json tuning entry. */
export interface ConfigValue {
  value: number;
  min: number;
  max: number;
  step: number;
}

/** data/config.json: an entry per tuning value, plus the plain-number seed. */
export interface ConfigData {
  seed?: number;
  [key: string]: ConfigValue | number | undefined;
}

/** A customer's order: how many of each item. */
export interface Order {
  egg: number;
  meat: number;
  soy: number;
}

/** One customer in the queue. */
export interface Customer {
  kind: string;
  name: string;
  order: Order;
  served: Order;
  x: number;
  tx: number;
  patience: number;
  maxPatience: number;
  state: string;
}

/** One line of the day's ledger. */
export interface DayLine {
  text: string;
  amt: number;
}

/** A coin or amount floating up from a customer. */
export interface FloatText {
  x: number;
  y: number;
  t: number;
  text: string;
  col: string;
}

/** One answer in a choice dialog. */
export interface ChoiceOption {
  label: string;
  fn: () => void;
}

/** A choice dialog paused over the game. */
export interface Choice {
  text: string;
  options: ChoiceOption[];
  sel: number;
}

/** The whole run's state. Keys are what the checks read. */
export interface GameState {
  t: number;
  day: number;
  phase: string;
  money: number;
  eggPrice: number;
  meatPrice: number;
  stockEgg: number;
  stockMeat: number;
  stockSoy: number;
  rep: number;
  income: number;
  cost: number;
  soldToday: number;
  leftover: number;
  dayLines: DayLine[];
  log: string[];
  queue: Customer[];
  arrivals: Customer[];
  spawnT: number;
  target: number;
  goalDone: boolean;
  weather: string;
  costMul: number;
  memoryGift: boolean;
  creditGiven: boolean;
  creditReturned: boolean;
  protection: number;
  rentPaid: boolean;
  choice: Choice | null;
  ending: string | null;
  floats: FloatText[];
  flash: { text: string; t: number } | null;
  windowsLit: number;
  prepField: number;
  hint: string;
  shopName: string;
}
