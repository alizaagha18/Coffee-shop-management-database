import { useState } from 'react';
import Login from './Login';
import CashierApp from './cashier/CashierApp';
import Member3Dashboard from './member3/Member3Screens';

// Role decides the home screen (see the app flow diagram):
// Cashier -> cashier screens (Member 2); Manager, Barista and Admin ->
// start/end of day, stock, reports, menu and employees (Member 3).
export default function App() {
  const [user, setUser] = useState(null);

  if (!user) return <Login onLogin={setUser} />;
  if (user.role === 'Cashier') return <CashierApp user={user} onLogout={() => setUser(null)} />;

  return (
    <div>
      <p style={{ padding: '12px 24px', margin: 0 }}>
        Logged in as {user.name} ({user.role}), branch {user.location_id}{' '}
        <button onClick={() => setUser(null)}>Log out</button>
      </p>
      <Member3Dashboard user={user} />
    </div>
  );
}
