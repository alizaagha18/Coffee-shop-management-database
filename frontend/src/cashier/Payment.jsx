import { useEffect, useState } from 'react';
import { api } from '../api';
import { pkr, TAX } from '../format';

export default function Payment({ orderId, go }) {
  const [data, setData] = useState(null);
  const [method, setMethod] = useState('Cash');
  const [given, setGiven] = useState('');
  const [error, setError] = useState('');
  const [done, setDone] = useState(null);

  useEffect(() => {
    api(`/orders/${orderId}`).then(setData).catch((e) => setError(e.message));
  }, [orderId]);

  if (!data) return error ? <div className="error">{error}</div> : <p>Loading...</p>;
  const { order, items } = data;

  // display only: the database recalculates the real total when you pay
  const subtotal = items.reduce((s, i) => s + Number(i.line_total), 0) - Number(order.discount_amount || 0);
  const total = Math.round(subtotal * (1 + TAX[method] / 100) * 100) / 100;
  const change = Number(given || 0) - total;

  async function pay() {
    setError('');
    try {
      setDone(await api(`/orders/${orderId}/settle`, {
        method: 'POST', body: { method, amount_given: Number(given) },
      }));
    } catch (e) { setError(e.message); }
  }

  if (done) {
    return (
      <>
        <h2>Payment received</h2>
        <div className="ok">
          <p>Order #{order.order_id} settled by {method}.</p>
          <p>Total {pkr(done.total)} (tax {done.tax_percentage}%)</p>
          <p className="big">Change to give: {pkr(done.change)}</p>
        </div>
        <p><button className="primary" onClick={() => go('running')}>Back to running orders</button></p>
      </>
    );
  }

  return (
    <>
      <h2>Payment · Order #{order.order_id}</h2>
      {error && <div className="error">{error}</div>}
      <div className="card" style={{ maxWidth: 520 }}>
        <table>
          <tbody>
            {items.map((i) => (
              <tr key={i.item_id + i.size}>
                <td>{i.quantity} × {i.item_name} ({i.size})</td><td>{pkr(i.line_total)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {Number(order.discount_amount) > 0 && <p>Discount: −{pkr(order.discount_amount)}</p>}

        <div className="row methods">
          {Object.keys(TAX).map((m) => (
            <button key={m} className={method === m ? 'chosen' : ''} onClick={() => setMethod(m)}>
              {m}<br /><small>tax {TAX[m]}%</small>
            </button>
          ))}
        </div>

        <p className="big">Total: {pkr(total)}</p>
        <div className="row">
          <label>Amount given</label>
          <input type="number" min="0" value={given} onChange={(e) => setGiven(e.target.value)} />
        </div>
        {given !== '' && (
          <p>{change >= 0 ? `Change: ${pkr(change)}` : `Short by ${pkr(-change)}`}</p>
        )}
        <div className="row">
          <button className="primary" disabled={given === '' || change < 0} onClick={pay}>
            Take payment
          </button>
          <button onClick={() => go('edit', order.order_id)}>Back to items</button>
        </div>
      </div>
    </>
  );
}
