import { useState } from 'react';
import RunningOrders from './RunningOrders';
import NewOrder from './NewOrder';
import OrderEditor from './OrderEditor';
import Payment from './Payment';
import CancelOrder from './CancelOrder';
import './cashier.css';

// One piece of state decides which cashier screen is showing.
export default function CashierApp({ user, onLogout }) {
  const [view, setView] = useState({ name: 'running', orderId: null });
  const go = (name, orderId = null) => setView({ name, orderId });
  const { name, orderId } = view;

  return (
    <div className="cashier">
      <nav>
        <h3>Coffee Shop</h3>
        <small>Employee {user.employee_id} · {user.role}</small>
        <button className={name === 'running' ? 'active' : ''} onClick={() => go('running')}>
          Running orders
        </button>
        <button className={name === 'new' ? 'active' : ''} onClick={() => go('new')}>
          New order
        </button>
        <div className="spacer" />
        <button onClick={onLogout}>Log out</button>
      </nav>
      <main>
        {name === 'running' && <RunningOrders user={user} go={go} />}
        {name === 'new' && <NewOrder user={user} go={go} />}
        {name === 'edit' && <OrderEditor orderId={orderId} go={go} />}
        {name === 'pay' && <Payment orderId={orderId} go={go} />}
        {name === 'cancel' && <CancelOrder orderId={orderId} go={go} />}
      </main>
    </div>
  );
}
