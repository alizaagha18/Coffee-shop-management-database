import { useState } from 'react';
import { api } from '../api';

const TYPES = ['Dine-in', 'Delivery', 'Pick-up'];

export default function NewOrder({ user, go }) {
  const [type, setType] = useState('Dine-in');
  const [table, setTable] = useState('');
  const [phone, setPhone] = useState('');
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [address, setAddress] = useState('');
  const [found, setFound] = useState(null); // null = not looked up yet, false = new customer
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  async function lookup() {
    setError('');
    try {
      const c = await api(`/customers/lookup?phone=${encodeURIComponent(phone)}`);
      if (c) {
        setFound(true);
        setName(c.customer_name || '');
        setEmail(c.customer_email || '');
        setAddress(c.customer_address || '');
      } else {
        setFound(false);
      }
    } catch (e) { setError(e.message); }
  }

  async function submit(e) {
    e.preventDefault();
    setError('');
    setBusy(true);
    try {
      const { order_id } = await api('/orders', {
        method: 'POST',
        body: {
          location_id: user.location_id,
          employee_id: user.employee_id,
          order_type: type,
          table_number: type === 'Dine-in' ? Number(table) : null,
          customer_name: name, customer_phone: phone,
          customer_email: email, customer_address: address,
        },
      });
      go('edit', order_id); // next: add items
    } catch (err) { setError(err.message); }
    finally { setBusy(false); }
  }

  return (
    <>
      <h2>New order</h2>
      <form className="card" onSubmit={submit} style={{ maxWidth: 520 }}>
        {error && <div className="error">{error}</div>}
        <div className="row">
          {TYPES.map((t) => (
            <label key={t}>
              <input type="radio" name="type" checked={type === t}
                     onChange={() => { setType(t); setFound(null); }} /> {t}
            </label>
          ))}
        </div>

        {type === 'Dine-in' ? (
          <div className="row">
            <input type="number" min="1" placeholder="Table number" value={table}
                   onChange={(e) => setTable(e.target.value)} required />
          </div>
        ) : (
          <>
            <div className="row">
              <input placeholder="Phone (03XXXXXXXXX)" value={phone} maxLength={11}
                     onChange={(e) => { setPhone(e.target.value); setFound(null); }} required />
              <button type="button" onClick={lookup}>Look up</button>
              {found === true && <span className="pill">Existing customer</span>}
              {found === false && <span className="pill">New customer</span>}
            </div>
            <div className="row">
              <input placeholder="Name" value={name} onChange={(e) => setName(e.target.value)}
                     disabled={found === true} />
              <input placeholder="Email (optional)" value={email}
                     onChange={(e) => setEmail(e.target.value)} disabled={found === true} />
            </div>
            <div className="row">
              <input style={{ width: '100%' }}
                     placeholder={type === 'Delivery' ? 'Delivery address (required)' : 'Address (optional)'}
                     value={address} onChange={(e) => setAddress(e.target.value)} />
            </div>
            <p className="muted">A new address replaces the one saved for this customer.</p>
          </>
        )}

        <button className="primary" disabled={busy}>{busy ? 'Creating...' : 'Start order'}</button>
      </form>
    </>
  );
}
