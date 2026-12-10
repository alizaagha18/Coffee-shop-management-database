import { useState } from 'react';
import { api } from './api';

export default function Login({ onLogin }) {
  const [employeeId, setEmployeeId] = useState('');
  const [cnic, setCnic] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  async function submit(e) {
    e.preventDefault();
    setError('');
    setBusy(true);
    try {
      const employee = await api('/login', {
        method: 'POST',
        body: { employee_id: Number(employeeId), cnic_last4: cnic },
      });
      onLogin(employee);
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <form onSubmit={submit} style={{ maxWidth: 320, margin: '80px auto', display: 'grid', gap: 12 }}>
      <h1>Coffee Shop Login</h1>
      <input placeholder="Employee ID" inputMode="numeric" value={employeeId}
             onChange={(e) => setEmployeeId(e.target.value)} required />
      <input placeholder="Last 4 digits of CNIC" maxLength={4} inputMode="numeric"
             value={cnic} onChange={(e) => setCnic(e.target.value)} required />
      <button disabled={busy}>{busy ? 'Checking...' : 'Log in'}</button>
      {error && <p style={{ color: 'crimson' }}>{error}</p>}
    </form>
  );
}
