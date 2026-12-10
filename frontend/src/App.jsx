import { useState } from 'react';
import Login from './Login';
import CashierApp from './cashier/CashierApp';

// Role decides the home screen (see the app flow diagram).
// Manager, Barista and Admin dashboards are Member 3's screens.
export default function App() {
  const [user, setUser] = useState(null);

  if (!user) return <Login onLogin={setUser} />;
  if (user.role === 'Cashier') return <CashierApp user={user} onLogout={() => setUser(null)} />;

  return (
    <div style={{ padding: 24 }}>
      <p>
        Logged in as employee {user.employee_id} ({user.role}), branch {user.location_id}{' '}
        <button onClick={() => setUser(null)}>Log out</button>
      </p>
      <h2>{user.role === 'Admin' ? 'Admin dashboard' : 'Manager dashboard'}</h2>
      <p>Screens for this role are built by Member 3.</p>
    </div>
  );
}
