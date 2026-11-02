export type SuggestionKind =
  | "expense"
  | "bill"
  | "document"
  | "task"
  | "event"
  | "shoppingList"
  | "shoppingItem"
  | "reminder"
  | "folder";
export type EntitySuggestion = {
  title: string;
  profile?: string;
  category?: string;
  paymentMethod?: string;
  documentType?: string;
  taskType?: string;
  location?: string;
  quantity?: string;
};
