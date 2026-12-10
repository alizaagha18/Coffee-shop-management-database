import { useState } from 'react';
import { api } from '../api';

export default function CancelOrder({ orderId, go }) {
  const [reason, setReason] = useState('');
  const [error, setError] = useState('');

  async function submit(e) {
    e.preventDefault();
    setError('');
    try {
      await api(`/orders/${orderId}/cancel`, { method: 'POST', body: { reason } });
      go('running');
    } catch (err) { setError(err.message); }
  }

  return (
    <>
      <h2>Cancel order #{orderId}</h2>
      <form className="card" onSubmit={submit} style={{ maxWidth: 480 }}>
        {error && <div className="error">{error}</div>}
        <p>Only a Running order can be cancelled. A reason is required.</p>
        <textarea rows={3} style={{ width: '100%' }} placeholder="Why is this order being cancelled?"
                  value={reason} onChange={(e) => setReason(e.target.value)} required />
        <div className="row">
          <button className="danger">Cancel this order</button>
          <button type="button" onClick={() => go('running')}>Keep it</button>
        </div>
      </form>
    </>
  );
}
