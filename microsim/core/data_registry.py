"""Central registry for all external data used by models."""


class DataRegistry:
    """Central store for all external data that models might need."""
    
    def __init__(self):
        self.data = {}
    
    def register(self, key: str, value):
        """Store a dataset."""
        self.data[key] = value
    
    def get(self, key: str):
        """Retrieve a dataset."""
        return self.data.get(key)
    
    def list_keys(self):
        """List all registered data keys."""
        return list(self.data.keys())
