export const pkr = (n) =>
  'Rs ' + Number(n || 0).toLocaleString('en-PK', { maximumFractionDigits: 2 });

export const TAX = { Cash: 14, Card: 8, Online: 8 };
