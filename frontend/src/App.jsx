import { useState } from 'react';
import Login from './Login';
import CashierApp from './cashier/CashierApp';
import Member3Dashboard from './member3/Member3Screens';

export default function App() {
  const [user, setUser] = useState(null);

  if (!user) return <Login onLogin={setUser} />;
  if (user.role === 'Cashier') return <CashierApp user={user} onLogout={() => setUser(null)} />;

  return (
    <div>
      <p style={{ padding: '8px 16px', margin: 0 }}>
        Logged in as employee {user.employee_id} ({user.role}), branch {user.location_id}{' '}
        <button onClick={() => setUser(null)}>Log out</button>
      </p>
      <Member3Dashboard user={user} />
    </div>
  );
}
