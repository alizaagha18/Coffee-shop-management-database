
import { useEffect, useState } from 'react';

export default function App() {
  const [menu, setMenu] = useState([]);

  useEffect(() => {
    fetch('http://localhost:5000/menu')
      .then(r => r.json())
      .then(setMenu)
      .catch(err => console.error('Menu error:', err));
  }, []);

  return (
    <div>
      <h1>Menu</h1>
      <ul>
        {menu.map(m => (
          <li key={m.item_id}>
            {m.item_name} ({m.category}): {m.base_price}
            {m.large_price ? ` / ${m.large_price}` : ''}
          </li>
        ))}
      </ul>
    </div>
  );
}
